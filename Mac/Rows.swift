import Foundation

// Each page owns a single Rust allocation handle. It never mutates after packing.
final class PackedPage {
  let handle: OpaquePointer
  let start: Int
  let columns: Int
  init(_ handle: OpaquePointer, start: Int, columns: Int) {
    self.handle = handle
    self.start = start
    self.columns = columns
  }
  deinit { sl_free(handle) }
  func value(_ row: Int, _ col: Int) -> String? {
    var n = 0
    guard let bytes = sl_cell(handle, (row - start) * columns + col, &n) else { return nil }
    return withExtendedLifetime(self) {
      String(decoding: UnsafeBufferPointer(start: bytes, count: n), as: UTF8.self)
    }
  }
}

struct Rows: RandomAccessCollection, ExpressibleByArrayLiteral {
  var pages = [PackedPage]()
  var loaded = 0
  var materialized = [Row]()
  var changes: Changes?
  var selection: [Int]?
  init(arrayLiteral elements: Row...) { materialized = elements }
  var startIndex: Int { 0 }
  var endIndex: Int {
    selection?.count ?? changes?.pairs.count ?? (pages.isEmpty ? materialized.count : loaded)
  }
  mutating func append(_ row: Row) { materialized.append(row) }
  private func page(_ row: Int) -> PackedPage {
    var low = 0
    var high = pages.count
    while low + 1 < high {
      let mid = (low + high) / 2
      if pages[mid].start <= row { low = mid } else { high = mid }
    }
    return pages[low]
  }
  func value(_ index: Int, _ col: Int) -> String? {
    let row = selection?[index] ?? index
    if let changes { return changes.value(row, col) }
    return pages.isEmpty ? materialized[row][col] : page(row).value(row, col)
  }
  subscript(_ index: Int) -> Row {
    let row = selection?[index] ?? index
    if let changes { return (0...changes.fields.count).map { changes.value(row, $0) } }
    if pages.isEmpty { return materialized[row] }
    let p = page(row)
    return (0..<p.columns).map { p.value(row, $0) }
  }
}

extension Rows {
  func matching(_ search: String, exact: Match?, operation: Operation) -> [Int] {
    var indices = [Int]()
    if !pages.isEmpty && !search.isEmpty && search.utf8.allSatisfy({ $0 < 128 }) {
      let query = Array(search.utf8)
      for (i, p) in pages.enumerated() {
        if operation.isCancelled { return [] }
        let limit = i + 1 < pages.count ? pages[i + 1].start : loaded
        let n = limit - p.start
        if n == 0 { continue }
        var mask = [UInt8](repeating: 0, count: n)
        sl_search(p.handle, p.columns, query, query.count, &mask, n)
        for offset in mask.indices where mask[offset] != 0 {
          let row = p.start + offset
          if let exact, !identical(p.value(row, exact.column), exact.value) { continue }
          indices.append(row)
        }
      }
    } else {
      for index in self.indices {
        if index % 1024 == 0 && operation.isCancelled { return [] }
        if let exact, !identical(value(index, exact.column), exact.value) { continue }
        if search.isEmpty
          || self[index].contains(where: { ($0 ?? "NULL").localizedCaseInsensitiveContains(search) }
          )
        {
          indices.append(selection?[index] ?? index)
        }
      }
    }
    return indices
  }
}
