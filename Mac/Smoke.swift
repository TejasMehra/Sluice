import AppKit

extension Workspace {
  func checkDemo(_ step: Int = 0) {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
      if self.task != nil || self.status.stringValue == "Working…" {
        self.checkDemo(step)
        return
      }
      print(step, self.status.stringValue)
      fflush(stdout)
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
        let view = self.window.contentView!
        let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: rep)
        try! rep.representation(using: .png, properties: [:])!.write(
          to: URL(fileURLWithPath: "build/review.png"))
        precondition(self.visible.rows.count == 1143)
        precondition(self.changes?.counts == [1143, 0, 0, 8857])
        let b = NSButton()
        b.tag = self.flows.firstIndex { $0.0.title == "Still failed" }!
        self.selectFlow(b)
      case 3:
        precondition(self.visible.rows.count == 285)
        self.filter.stringValue = "failed"
        self.refresh()
      case 4:
        precondition(self.visible.rows.count == 285)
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
        precondition(changes.rows.map { $0[0] } == ["Added", "Changed", "Removed"])
        for key in ["1", nil] {
          let invalid = ResultSet(fields: baseline.fields, rows: [["1", nil], [key, nil]])
          precondition((try? invalid.diff(from: baseline)) == nil)
        }
        self.newDraft()
        self.editor.string = "SELECT 42;"
        self.switchDraft(0)
        self.switchDraft(self.drafts.count - 1)
        precondition(self.editor.string == "SELECT 42;")
        self.togglePin()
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
      case 12:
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
        self.runSQL("SELECT status, id FROM deliveries ORDER BY id")
      case 13:
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let bad = try? Baseline(
          self.result, date: Date(), endpoint: self.baselineTarget, sql: self.lastSQL, key: 0)
        precondition(bad == nil)
        let b = try! Baseline(
          self.result, date: Date(), endpoint: self.baselineTarget, sql: self.lastSQL, key: 1)
        try! b.write(dir)
        precondition((try? Baseline.load(dir, endpoint: ["different"])) == nil)
        let doc = try! Baseline.load(dir, endpoint: self.baselineTarget)
        self.restore(doc, name: "Saved check")
        precondition(self.task == nil && self.keyMenu.indexOfSelectedItem == 1)
        self.execute()
      default:
        precondition(self.changes?.counts == [0, 0, 0, 10000] && self.visible.rows.isEmpty)
        print("Demo checks passed")
        NSApp.terminate(nil)
        return
      }
      self.checkDemo(step + 1)
    }
  }
}

extension Workspace {
  func checkClient(_ step: Int = 0) {
    if step == 0 {
      let suite = "test." + UUID().uuidString
      let defaults = UserDefaults(suiteName: suite)!
      defer { defaults.removePersistentDomain(forName: suite) }
      store = ProfileStore(defaults: defaults)
      store.entries["Test"] = activeEndpoint
      password.stringValue = "not-persisted"
      loadProfiles()
      profiles.selectItem(at: 1)
      selectProfile()
      precondition(password.stringValue.isEmpty && store.entries["Test"] == activeEndpoint)
      execute()
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
      if self.task != nil {
        self.checkClient(1)
        return
      }
      precondition(self.result.error == nil && self.result.rows.first?[1] == "explorer")
      let view = self.window.contentView!
      let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
      view.cacheDisplay(in: view.bounds, to: rep)
      try! rep.representation(using: .png, properties: [:])!.write(
        to: URL(fileURLWithPath: "build/client.png"))
      print("Normal connection screen passed")
      NSApp.terminate(nil)
    }
  }
}

extension Workspace {
  func checkWelcome(_ attempt: Int = 0) {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
      precondition(attempt < 45)
      guard self.task == nil, self.visible.rows.changes != nil else {
        self.checkWelcome(attempt + 1)
        return
      }
      precondition(self.visible.rows.count == 1143 && self.editor.string == retrySQL)
      precondition(self.flows.contains { $0.0.title == "Still failed" && $0.1 == 285 })
      print("First-launch demo passed")
      NSApp.terminate(nil)
    }
  }
}
