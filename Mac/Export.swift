import Foundation

extension ResultSet {
  // Keep the destination intact until the entire export has been written.
  func export(to url: URL) throws {
    let fs = FileManager.default
    let temp = url.deletingLastPathComponent().appendingPathComponent(
      ".sluice-\(UUID().uuidString).tmp")
    guard fs.createFile(atPath: temp.path, contents: nil, attributes: [.posixPermissions: 0o600])
    else {
      throw Failure("Cannot create a temporary file in the export folder.")
    }
    defer { try? fs.removeItem(at: temp) }
    let file = try FileHandle(forWritingTo: temp)
    var buffer = Data()
    func write(_ row: Row) throws {
      for (i, cell) in row.enumerated() {
        if i > 0 { buffer.append(44) }
        if let cell {
          buffer.append(34)
          for byte in cell.utf8 {
            if byte == 34 { buffer.append(34) }
            buffer.append(byte)
          }
          buffer.append(34)
        }
      }
      buffer.append(contentsOf: [13, 10])
      if buffer.count >= 262144 {
        try file.write(contentsOf: buffer)
        buffer.removeAll(keepingCapacity: true)
      }
    }
    try write(fields)
    for row in rows { try write(row) }
    try file.write(contentsOf: buffer)
    try file.close()
    if fs.fileExists(atPath: url.path) {
      _ = try fs.replaceItemAt(url, withItemAt: temp)
    } else {
      try fs.moveItem(at: temp, to: url)
    }
  }
}
