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
      default:
        precondition(self.result.error != nil)
        print("Demo checks passed")
        NSApp.terminate(nil)
        return
      }
      self.checkDemo(step + 1)
    }
  }
}
