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
  var selection: [Int]?
  init(arrayLiteral elements: Row...) { materialized = elements }
  var startIndex: Int { 0 }
  var endIndex: Int { selection?.count ?? (pages.isEmpty ? materialized.count : loaded) }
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
    return pages.isEmpty ? materialized[row][col] : page(row).value(row, col)
  }
  subscript(_ index: Int) -> Row {
    let row = selection?[index] ?? index
    if pages.isEmpty { return materialized[row] }
    let p = page(row)
    return (0..<p.columns).map { p.value(row, $0) }
  }
}
