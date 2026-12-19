import AppKit

extension Workspace {
  func checkDemo(_ step: Int = 0) {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
      if self.task != nil || self.status.stringValue == "Working…" {
        self.checkDemo(step)
        return
      }
      print(step, self.status.stringValue)
      switch step {
      case 0:
        precondition(self.visible.rows.count == 10000)
        self.table.selectRowIndexes([6], byExtendingSelection: false)
        precondition(self.inspector.string.contains("invoice.paid"))
        self.togglePin()
        self.table.selectRowIndexes([6], byExtendingSelection: false)
      case 1:
        let view = self.window.contentView!
        let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: rep)
        try! rep.representation(using: .png, properties: [:])!.write(
          to: URL(fileURLWithPath: "build/demo.png"))
        self.retry()
      case 2:
        self.toggleDiff()
      case 3:
        precondition(self.visible.rows.count == 2856)
        self.filter.stringValue = "failed"
        self.refresh()
      case 4:
        precondition(self.visible.rows.count == 1428)
        self.editor.string = "SELECT pg_sleep(12)"
        self.execute()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.task?.cancel() }
      case 5:
        precondition(self.result.error?.lowercased().contains("cancel") == true)
        self.editor.string = "DELETE FROM deliveries RETURNING id"
        self.execute()
      case 6:
        precondition(self.result.error != nil)
        self.editor.string = "SELECT 1; SELECT 2"
        self.execute()
      case 7:
        precondition(self.result.error != nil)
        self.editor.string = "SELECT i AS id FROM generate_series(1,1000000) i"
        self.execute()
      case 8:
        precondition(self.result.rows.count == 1_000_000 && self.result.error == nil)
        self.jumpField.stringValue = "750000"
        self.jump()
        precondition(self.inspector.string.contains("750000"))
        let found = self.result.rows.matching("750000", exact: nil, operation: Operation())
        precondition(found == [749999])
        self.editor.string = "SELECT i AS id FROM generate_series(1,1000001) i"
        self.execute()
      case 9:
        precondition(
          self.result.rows.count == 1_000_000 && self.result.error != nil && !self.compare.isEnabled
        )
        let baseline = ResultSet(fields: ["id", "val"], rows: [["1", nil], ["2", "gone"]])
        let current = ResultSet(fields: ["id", "val"], rows: [["3", "added"], ["1", ""]])
        let changes = try! current.diff(from: baseline)
        precondition(changes.rows.map { $0[0] } == ["Added", "Before", "After", "Removed"])
        for key in ["1", nil] {
          let invalid = ResultSet(fields: baseline.fields, rows: [["1", nil], [key, nil]])
          precondition((try? invalid.diff(from: baseline)) == nil)
        }
        self.newDraft()
        self.editor.string = "SELECT 42;"
        self.switchDraft(0)
        self.switchDraft(self.drafts.count - 1)
        precondition(self.editor.string == "SELECT 42;")
        self.runSQL(sample)
      case 10:
        precondition(self.groups.map { $0.count } == [6429, 2143, 1428])
        let clicked = NSButton()
        clicked.tag = 2
        self.chooseGroup(clicked)
      case 11:
        precondition(self.visible.rows.count == 1428)
        self.runSQL(
          "SELECT NULL::text AS missing, '' AS empty, 'नदी' AS word FROM generate_series(1,4097)")
      default:
        precondition(self.result.rows.count == 4097 && self.result.rows[4096] == [nil, "", "नदी"])
        let csv = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        do {
          defer { try? FileManager.default.removeItem(at: csv) }
          try self.result.export(to: csv)
          let tiny = ResultSet(fields: ["test", "empty", "null"], rows: [["a\"b,\nc", "", nil]])
          try tiny.export(to: csv)
          let text = try String(contentsOf: csv, encoding: .utf8)
          precondition(text == "\"test\",\"empty\",\"null\"\r\n\"a\"\"b,\nc\",\"\",\r\n")
        } catch { fatalError(error.localizedDescription) }
        print("Demo checks passed")
        NSApp.terminate(nil)
        return
      }
      self.checkDemo(step + 1)
    }
  }
}
