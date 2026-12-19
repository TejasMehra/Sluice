import Foundation

// Store references to rows, not a second copy of the query payload.
final class Changes {
  enum Kind: Int, CaseIterable {
    case changed, added, removed, unchanged
    var title: String { ["Changed", "Added", "Removed", "Unchanged"][rawValue] }
  }
  struct Pair {
    let old: Int?
    let new: Int?
    let kind: Kind
  }
  let before: Rows
  let after: Rows
  let fields: [String]
  let key: Int
  private(set) var pairs = [Pair]()
  private(set) var counts = [0, 0, 0, 0]
  private(set) var columnCounts: [Int]

  init(_ baseline: ResultSet, _ latest: ResultSet, key: Int = 0, operation: Operation? = nil) throws
  {
    guard baseline.fields.elementsEqual(latest.fields, by: identical),
      latest.fields.indices.contains(key), baseline.error == nil, latest.error == nil
    else {
      throw Failure("Compare complete results with the same columns in the same order.")
    }
    fields = latest.fields
    before = baseline.rows
    after = latest.rows
    self.key = key
    columnCounts = Array(repeating: 0, count: fields.count)
    var index = [Data: Int]()
    func token(_ rows: Rows, _ i: Int) throws -> Data {
      if i % 1024 == 0 && operation?.isCancelled == true { throw CancellationError() }
      guard let value = rows.value(i, key) else {
        throw Failure("The key contains NULL. Choose a different column.")
      }
      return Data(value.utf8)
    }
    for i in before.indices {
      guard try index.updateValue(i, forKey: token(before, i)) == nil else {
        throw Failure("Duplicate baseline key. Choose a unique column.")
      }
    }
    var matched = Array(repeating: false, count: before.count)
    for j in after.indices {
      // -1 marks a key seen in the new result, including newly inserted keys.
      let i = index.updateValue(-1, forKey: try token(after, j))
      guard let i else {
        pairs.append(Pair(old: nil, new: j, kind: .added))
        continue
      }
      guard i >= 0 else { throw Failure("Duplicate current key. Choose a unique column.") }
      matched[i] = true
      var kind = Kind.unchanged
      for c in fields.indices where c != key {
        if !identical(before.value(i, c), after.value(j, c)) {
          kind = .changed
          columnCounts[c] += 1
        }
      }
      pairs.append(Pair(old: i, new: j, kind: kind))
    }
    for i in before.indices where !matched[i] {
      pairs.append(Pair(old: i, new: nil, kind: .removed))
    }
    for p in pairs { counts[p.kind.rawValue] += 1 }
  }
  func value(_ row: Int, _ col: Int) -> String? {
    let pair = pairs[row]
    if col == 0 { return pair.kind.title }
    if let j = pair.new { return after.value(j, col - 1) }
    return before.value(pair.old!, col - 1)
  }
  func changed(_ row: Int, _ col: Int) -> Bool {
    let pair = pairs[row]
    guard col > 0, pair.kind == .changed, let i = pair.old, let j = pair.new else { return false }
    return !identical(before.value(i, col - 1), after.value(j, col - 1))
  }
  func view(kind: Kind? = nil, column: Int? = nil) -> ResultSet {
    var result = ResultSet(fields: ["Change"] + fields)
    result.rows.changes = self
    result.rows.selection = pairs.indices.filter { i in
      if let column { return changed(i, column + 1) }
      if let kind { return pairs[i].kind == kind }
      return pairs[i].kind != .unchanged
    }
    return result
  }
}
