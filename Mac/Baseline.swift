import AppKit

// Only an explicit Save writes query data. A file never supplies credentials or
// overrides the active connection. Opening a file never executes its SQL.
struct Baseline: Codable {
  let version: Int
  let date: Date
  let endpoint: [String]
  let sql: String
  let fields: [String]
  let key: Int
  let rows: [Row]
  static let limit = 16 * 1024 * 1024
  init(_ data: ResultSet, date: Date, endpoint: [String], sql: String, key: Int) throws {
    guard data.error == nil, data.rows.selection == nil, data.rows.changes == nil,
      data.fields.indices.contains(key), data.rows.count <= 100000,
      data.bytes <= Self.limit, data.rows.count * data.fields.count <= 1_000_000
    else {
      throw Failure(
        "Save a complete query with at most 100,000 rows, one million cells and 16 MiB.")
    }
    version = 1
    self.date = date
    self.endpoint = endpoint
    self.sql = sql
    fields = data.fields
    self.key = key
    rows = Array(data.rows)
    try validate(endpoint)
  }
  func validate(_ target: [String]) throws {
    guard target.elementsEqual(endpoint, by: identical) else {
      throw Failure(
        "This baseline belongs to a different host, port, role or database. Connect to its original source first."
      )
    }
    guard version == 1, fields.indices.contains(key), !sql.utf8.contains(0), rows.count <= 100000,
      rows.count * fields.count <= 1_000_000
    else { throw Failure("Unsupported baseline format.") }
    var seen = Set<Data>()
    for row in rows {
      guard row.count == fields.count, let id = row[key], seen.insert(Data(id.utf8)).inserted else {
        throw Failure("Choose a unique, non-null key before saving.")
      }
    }
  }
  func write(_ url: URL) throws {
    let data = try JSONEncoder().encode(self)
    guard data.count <= Self.limit else {
      throw Failure("Encoded file exceeds 16 MiB. Narrow the query.")
    }
    let temp = url.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: temp) }
    guard
      FileManager.default.createFile(
        atPath: temp.path, contents: nil, attributes: [.posixPermissions: 0o600])
    else { throw Failure("Cannot write to this folder.") }
    let handle = try FileHandle(forWritingTo: temp)
    try handle.write(contentsOf: data)
    try handle.close()
    guard rename(temp.path, url.path) == 0 else { throw Failure("Cannot replace this file.") }
  }
  static func load(_ url: URL, endpoint: [String]) throws -> Self {
    let file = try FileHandle(forReadingFrom: url)
    defer { try? file.close() }
    guard let data = try file.read(upToCount: limit + 1), data.count <= limit else {
      throw Failure("Choose a baseline up to 16 MiB.")
    }
    let doc = try JSONDecoder().decode(Self.self, from: data)
    try doc.validate(endpoint)
    return doc
  }
  var result: ResultSet {
    var value = ResultSet(fields: fields)
    value.rows.materialized = rows
    return value
  }
}

extension Workspace {
  var baselineTarget: [String] { demo ? ["Sluice demo v1"] : activeEndpoint }
  @objc func saveBaseline() {
    guard task == nil, endpoint == activeEndpoint, !result.fields.isEmpty, result.error == nil,
      !showingDiff
    else {
      report("Run a complete query and switch to All rows before saving.")
      return
    }
    let panel = NSSavePanel()
    panel.nameFieldStringValue = "Baseline.sluice"
    panel.message =
      "Save the last executed SQL, endpoint, role and ALL returned rows as unencrypted text. Grid filters are ignored. Choose a private location."
    guard panel.runModal() == .OK, let url = panel.url else { return }
    let data = result
    let sql = lastSQL
    let target = baselineTarget
    let key = keyMenu.indexOfSelectedItem
    let date = runDate
    report("Saving baseline…")
    DispatchQueue.global().async {
      do {
        let doc = try Baseline(data, date: date, endpoint: target, sql: sql, key: key)
        try doc.write(url)
        DispatchQueue.main.async {
          self.report("Saved \(url.lastPathComponent) · Open it to review and rerun.")
        }
      } catch { DispatchQueue.main.async { self.report(error.localizedDescription) } }
    }
  }
  @objc func openBaseline() {
    guard task == nil else { return }
    let panel = NSOpenPanel()
    panel.message =
      "Choose a trusted .sluice baseline for the current connection. Review the SQL before running."
    guard panel.runModal() == .OK, let url = panel.url else { return }
    let target = baselineTarget
    let ticket = generation
    DispatchQueue.global().async {
      do {
        let doc = try Baseline.load(url, endpoint: target)
        DispatchQueue.main.async {
          guard self.task == nil, self.generation == ticket, self.baselineTarget == target else {
            return
          }
          self.restore(doc, name: url.deletingPathExtension().lastPathComponent)
        }
      } catch { DispatchQueue.main.async { self.report(error.localizedDescription) } }
    }
  }
  func restore(_ doc: Baseline, name: String) {
    generation += 1
    work.cancelAllOperations()
    addDraft(Draft(title: name, sql: doc.sql))
    endpoint = activeEndpoint
    source = identity
    lastSQL = doc.sql
    runDate = doc.date
    result = doc.result
    snapshot = result
    pinnedSQL = doc.sql
    pinnedDate = doc.date
    changes = nil
    showingDiff = false
    catalog = false
    pin.title = "Unpin"
    pin.isEnabled = true
    compare.isEnabled = false
    compare.title = "Compare"
    context = "Saved baseline"
    match = nil
    filter.stringValue = ""
    metrics.stringValue = "From disk"
    configureKeys(doc.fields, selected: doc.key)
    display(result)
    report("Saved baseline · \(stamp(doc.date)) · Review SQL, then run to compare.")
  }
}
