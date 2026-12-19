import Foundation

func identical(_ a: String?, _ b: String?) -> Bool {
  if let a, let b { return a.utf8.elementsEqual(b.utf8) }
  return a == nil && b == nil
}
typealias Row = [String?]
struct ResultSet {
  var fields = [String]()
  var rows: Rows = []
  var error: String?
  var bytes = 0

  func diff(from old: ResultSet) throws -> ResultSet {
    try Changes(old, self).view()
  }
}
struct Failure: LocalizedError {
  let errorDescription: String?
  init(_ message: String) { errorDescription = message }
}
struct Connection {
  var host: String, port: String, database: String, user: String, password: String
  var parameters: String {
    let ssl =
      ["localhost", "127.0.0.1", "::1"].contains(host) || host.hasPrefix("/")
      ? "prefer" : "verify-full"
    return [
      "host": host, "port": port, "dbname": database, "user": user, "password": password,
      "sslmode": ssl, "connect_timeout": "7", "client_encoding": "UTF8",
      "application_name": "Sluice",
    ]
    .map { key, value in
      let escaped = value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(
        of: "'", with: "\\'")
      return "\(key)='\(escaped)'"
    }.joined(separator: " ")
  }
}
final class Query {
  private let lock = NSLock()
  private var token: OpaquePointer?
  private var stopped = false

  func cancel() {
    lock.lock()
    stopped = true
    if let token {
      self.token = nil
      DispatchQueue.global().async {
        var message = [CChar](repeating: 0, count: 256)
        PQcancel(token, &message, 256)
        PQfreeCancel(token)
      }
    }
    lock.unlock()
  }

  func run(
    _ config: Connection, _ sql: String, preview: (ResultSet) -> Void = { _ in },
    progress: (Int) -> Void = { _ in }
  ) -> ResultSet {
    var data = ResultSet()
    guard let db = PQconnectdb(config.parameters) else {
      return ResultSet(error: "Connection failed")
    }
    defer {
      lock.lock()
      if let token { PQfreeCancel(token) }
      token = nil
      lock.unlock()
      PQfinish(db)
    }
    func failed() -> ResultSet { ResultSet(error: String(cString: PQerrorMessage(db))) }
    guard PQstatus(db) == CONNECTION_OK else { return failed() }
    guard let start = PQexec(db, "BEGIN READ ONLY; SET LOCAL statement_timeout = '60s'") else {
      return failed()
    }
    defer { PQclear(start) }
    guard PQresultStatus(start) == PGRES_COMMAND_OK else { return failed() }
    lock.lock()
    token = PQgetCancel(db)
    let skip = stopped
    lock.unlock()
    if skip { return ResultSet(error: "Cancelled") }
    guard PQsendQueryParams(db, sql, 0, nil, nil, nil, nil, 0) == 1,
      PQsetChunkedRowsMode(db, 2048) == 1
    else { return failed() }
    var nextPreview = 0.0
    while let result = PQgetResult(db) {
      defer { PQclear(result) }
      let status = PQresultStatus(result)
      guard status == PGRES_TUPLES_CHUNK || status == PGRES_TUPLES_OK else {
        let text = String(cString: PQresultErrorMessage(result))
        return ResultSet(error: text.isEmpty ? "Run one query returning rows." : text)
      }
      let columns = 0..<PQnfields(result)
      if data.fields.isEmpty { data.fields = columns.map { String(cString: PQfname(result, $0)) } }
      if status == PGRES_TUPLES_OK { return data }
      lock.lock()
      let cancelled = stopped
      lock.unlock()
      if cancelled { return ResultSet(error: "Cancelled") }
      var used = 0
      var count = 0
      let first = data.rows.count
      guard
        let handle = sl_pack(
          result, 192 * 1024 * 1024 - data.bytes, 1_000_000 - first, &used, &count)
      else { return ResultSet(error: "Unable to pack results") }
      data.rows.pages.append(PackedPage(handle, start: first, columns: columns.count))
      data.rows.loaded += count
      data.bytes += used
      if count < Int(PQntuples(result)) {
        data.error = "Partial result · limit reached. Narrow the query to compare."
        return data
      }
      let now = ProcessInfo.processInfo.systemUptime
      if now >= nextPreview {
        preview(data)
        progress(data.rows.count)
        nextPreview = now + 0.12
      }
    }
    return ResultSet(error: "Incomplete query response")
  }
}
