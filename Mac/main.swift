import AppKit

let env = ProcessInfo.processInfo.environment
let demo = env["SluiceDemo"] == "1"
let sample = "SELECT * FROM deliveries ORDER BY id;"
let retrySQL = """
  SELECT id, account, CASE WHEN status = 'failed' THEN 'delivered'
    ELSE status END AS status, latency_ms, payload
  FROM deliveries ORDER BY id;
  """

final class Workspace: NSObject, NSApplicationDelegate, NSTableViewDataSource, NSTableViewDelegate {
  let window = NSWindow(
    contentRect: NSRect(x: 0, y: 0, width: 1160, height: 760),
    styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
  let table = NSTableView()
  let editor = NSTextView()
  let inspector = NSTextView()
  let status = NSTextField(labelWithString: "Ready")
  let host = NSTextField(string: env["PGHOST"] ?? "localhost")
  let port = NSTextField(string: env["PGPORT"] ?? "5432")
  let user = NSTextField(string: env["PGUSER"] ?? NSUserName())
  let db = NSTextField(string: env["PGDATABASE"] ?? "postgres")
  let password = NSSecureTextField()
  let run = NSButton(title: "Run   ⌘↩", target: nil, action: #selector(execute))
  let pin = NSButton(title: "Pin result", target: nil, action: #selector(togglePin))
  let compare = NSButton(title: "Compare", target: nil, action: #selector(toggleDiff))
  let filter = NSSearchField()
  var task: Query?
  var result = ResultSet()
  var snapshot: ResultSet?
  var visible = ResultSet()
  var showingDiff = false
  var source = ""
  var generation = 0
  var config: Connection {
    Connection(
      host: host.stringValue, port: port.stringValue, database: db.stringValue,
      user: user.stringValue, password: password.stringValue)
  }
  var identity: String {
    "\(user.stringValue)@\(host.stringValue):\(port.stringValue)/\(db.stringValue)"
  }
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
  func applicationDidFinishLaunching(_ notification: Notification) {
    let bar = NSMenu()
    for (name, items) in [
      ("Sluice", [("Quit Sluice", "terminate:", "q")]),
      (
        "Edit",
        [
          ("Undo", "undo:", "z"), ("Redo", "redo:", "Z"), ("Cut", "cut:", "x"),
          ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a"),
        ]
      ),
    ] {
      let menu = NSMenu(title: name)
      bar.addItem(withTitle: name, action: nil, keyEquivalent: "").submenu = menu
      for (title, selector, key) in items {
        menu.addItem(withTitle: title, action: NSSelectorFromString(selector), keyEquivalent: key)
      }
    }
    NSApp.mainMenu = bar
    window.title = demo ? "Sluice   /   Demo workspace" : "Sluice   /   PostgreSQL"
    window.minSize = NSSize(width: 1030, height: 640)
    let root = NSStackView()
    root.orientation = .vertical
    root.spacing = 12
    root.edgeInsets = NSEdgeInsets(top: 16, left: 18, bottom: 16, right: 18)
    window.contentView = root
    func add(_ v: NSView) {
      root.addArrangedSubview(v)
      v.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -36).isActive = true
    }
    func line(_ views: [NSView]) {
      let stack = NSStackView(views: views)
      stack.spacing = 8
      add(stack)
    }
    func button(_ title: String, _ action: Selector) -> NSButton {
      NSButton(title: title, target: self, action: action)
    }
    let badge = NSTextField(labelWithString: "●   READ ONLY")
    badge.textColor = .systemTeal
    badge.font = .boldSystemFont(ofSize: 11)
    var connections: [NSView] = [badge]
    for (label, field, width) in [
      ("Host", host, 150), ("Port", port, 56), ("Database", db, 100), ("User", user, 100),
      ("Password", password, 100),
    ] {
      field.placeholderString = label
      field.widthAnchor.constraint(greaterThanOrEqualToConstant: CGFloat(width)).isActive = true
      field.lineBreakMode = .byTruncatingMiddle
      field.setContentHuggingPriority(.defaultLow, for: .horizontal)
      connections += [NSTextField(labelWithString: label), field]
    }
    line(connections)
    func pane(_ view: NSView) -> NSScrollView {
      let s = NSScrollView()
      s.hasVerticalScroller = true
      s.borderType = .bezelBorder
      if let t = view as? NSTextView {
        t.isRichText = false
        t.font = .monospacedSystemFont(ofSize: 14, weight: .regular)
        t.textContainerInset = NSSize(width: 10, height: 10)
        t.isAutomaticQuoteSubstitutionEnabled = false
        t.isAutomaticDashSubstitutionEnabled = false
        t.isAutomaticTextReplacementEnabled = false
        t.isAutomaticSpellingCorrectionEnabled = false
        t.allowsUndo = true
        t.autoresizingMask = [.width]
        t.isVerticallyResizable = true
        t.textContainer?.widthTracksTextView = true
        t.textContainer?.containerSize = NSSize(width: 400, height: CGFloat.greatestFiniteMagnitude)
      }
      s.documentView = view
      return s
    }
    editor.string = demo ? sample : "SELECT current_database(), current_user, version();"
    let sql = pane(editor)
    sql.heightAnchor.constraint(equalToConstant: 142).isActive = true
    add(sql)
    for b in [run, pin, compare] { b.target = self }
    run.keyEquivalent = "\r"
    run.keyEquivalentModifierMask = .command
    run.bezelColor = .systemTeal
    pin.isEnabled = false
    compare.isEnabled = false
    filter.placeholderString = "Filter loaded rows"
    filter.target = self
    filter.action = #selector(refresh)
    filter.sendsSearchStringImmediately = true
    filter.widthAnchor.constraint(equalToConstant: 190).isActive = true
    var buttons: [NSView] = [run, pin, compare, button("Tables", #selector(tables))]
    if demo { buttons += [button("Simulate retry", #selector(retry))] }
    line(
      buttons + [
        NSView(), filter, button("Copy rows", #selector(copyRows)),
        button("CSV…", #selector(exportCSV)),
      ])
    table.delegate = self
    table.dataSource = self
    table.usesAlternatingRowBackgroundColors = true
    table.allowsMultipleSelection = true
    table.allowsColumnReordering = false
    table.rowHeight = 26
    table.columnAutoresizingStyle = .noColumnAutoresizing
    let grid = pane(table)
    grid.hasHorizontalScroller = true
    inspector.isEditable = false
    inspector.string = "Select a row to inspect its values."
    let detail = pane(inspector)
    detail.widthAnchor.constraint(equalToConstant: 275).isActive = true
    let middle = NSStackView(views: [grid, detail])
    middle.alignment = .height
    add(middle)
    status.lineBreakMode = .byTruncatingTail
    status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    add(status)
    window.setContentSize(NSSize(width: 1160, height: 760))
    window.center()
    window.makeKeyAndOrderFront(nil)
    window.makeFirstResponder(editor)
    NSApp.activate(ignoringOtherApps: true)
    if demo {
      execute()
      if CommandLine.arguments.contains("--check") { checkDemo() }
    }
  }

  @objc func tables() {
    editor.string =
      "SELECT table_schema, table_name, table_type FROM information_schema.tables WHERE table_schema NOT IN ('pg_catalog','information_schema') ORDER BY 1,2;"
    execute()
  }
  @objc func retry() {
    editor.string = retrySQL
    execute()
  }
  func report(_ message: String) {
    status.stringValue = message
    status.toolTip = message
  }
  @objc func execute() {
    if let task {
      report("Cancelling…")
      task.cancel()
      return
    }
    let selection = editor.selectedRange()
    let sql =
      selection.length > 0 ? (editor.string as NSString).substring(with: selection) : editor.string
    let query = Query()
    task = query
    generation += 1
    let connection = config
    if identity != source {
      snapshot = nil
      pin.title = "Pin result"
    }
    source = identity
    run.title = "Cancel"
    pin.isEnabled = false
    compare.isEnabled = false
    showingDiff = false
    compare.title = "Compare"
    filter.stringValue = ""
    result = ResultSet()
    refresh()
    report("Connecting…")
    let start = Date()
    DispatchQueue.global(qos: .userInitiated).async {
      let data = query.run(connection, sql) { count in
        DispatchQueue.main.async { self.report("Loading \(count.formatted()) rows…") }
      }
      DispatchQueue.main.async {
        self.task = nil
        self.run.title = "Run   ⌘↩"
        self.result = data
        self.pin.isEnabled = self.snapshot != nil || data.error == nil
        self.compare.isEnabled = self.snapshot != nil && data.error == nil
        self.refresh()
        self.report(
          "\(self.status.stringValue)    ·    \(Int(Date().timeIntervalSince(start)*1000)) ms")
      }
    }
  }
  @objc func togglePin() {
    snapshot = snapshot == nil ? result : nil
    pin.title = snapshot == nil ? "Pin result" : "Unpin"
    compare.isEnabled = snapshot != nil && result.error == nil
    showingDiff = false
    compare.title = "Compare"
    refresh()
  }
  @objc func toggleDiff() {
    showingDiff.toggle()
    compare.title = showingDiff ? "All rows" : "Compare"
    refresh()
  }
  @objc func refresh() {
    generation += 1
    let version = generation
    let data = result
    let old = snapshot
    let diff = showingDiff
    let search = filter.stringValue
    if !diff && search.isEmpty {
      display(data)
      return
    }
    report("Working…")
    DispatchQueue.global(qos: .userInitiated).async {
      let output: ResultSet
      do {
        var rows = diff && old != nil ? try data.diff(from: old!) : data
        if !search.isEmpty {
          rows.rows = rows.rows.filter {
            $0.contains { ($0 ?? "NULL").localizedCaseInsensitiveContains(search) }
          }
        }
        output = rows
      } catch { output = ResultSet(error: error.localizedDescription) }
      DispatchQueue.main.async { if self.generation == version { self.display(output) } }
    }
  }
  func display(_ data: ResultSet) {
    table.deselectAll(nil)
    if data.fields != visible.fields {
      for c in table.tableColumns { table.removeTableColumn(c) }
      for (i, title) in data.fields.enumerated() {
        let c = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(String(i)))
        c.title = title
        c.width = title == "id" ? 80 : title == "payload" ? 360 : 155
        table.addTableColumn(c)
      }
    }
    visible = data
    table.reloadData()
    inspector.string = data.error ?? "Select a row to inspect its values."
    report(data.error ?? "\(data.rows.count.formatted()) rows    ·    \(source)")
  }
  func numberOfRows(in tableView: NSTableView) -> Int { visible.rows.count }
  func tableView(_ tv: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
    guard let id = column?.identifier, let i = Int(id.rawValue), visible.rows.indices.contains(row),
      visible.fields.indices.contains(i)
    else { return nil }
    let cell =
      tv.makeView(withIdentifier: id, owner: self) as? NSTextField
      ?? NSTextField(labelWithString: "")
    cell.identifier = id
    cell.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
    cell.lineBreakMode = .byTruncatingTail
    let value = visible.rows[row][i]
    cell.stringValue = value ?? "NULL"
    cell.textColor = value == nil ? .secondaryLabelColor : .labelColor
    if showingDiff && i == 0 {
      cell.textColor = ["After", "Added"].contains(value ?? "") ? .systemGreen : .systemOrange
    }
    return cell
  }
  func tableViewSelectionDidChange(_ notification: Notification) {
    let i = table.selectedRow
    guard visible.rows.indices.contains(i) else { return }
    inspector.string = zip(visible.fields, visible.rows[i]).map { field, value in
      var text = value ?? "NULL"
      if let data = value?.data(using: .utf8),
        let obj = try? JSONSerialization.jsonObject(with: data),
        let pretty = try? JSONSerialization.data(
          withJSONObject: obj, options: [.prettyPrinted, .sortedKeys])
      {
        text = String(decoding: pretty, as: UTF8.self)
      }
      return field + "\n" + text
    }.joined(separator: "\n\n")
    inspector.scrollToBeginningOfDocument(nil)
  }
  @objc func copyRows() {
    guard !table.selectedRowIndexes.isEmpty else {
      report("Select rows to copy.")
      return
    }
    let text = table.selectedRowIndexes.map {
      visible.rows[$0].map { $0 ?? "NULL" }.joined(separator: "\t")
    }.joined(separator: "\n")
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
    report("Copied \(table.selectedRowIndexes.count) rows")
  }
  @objc func exportCSV() {
    let panel = NSSavePanel()
    panel.nameFieldStringValue = "results.csv"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    let data = visible
    DispatchQueue.global().async {
      do {
        func line(_ row: Row) -> String {
          row.map { v in
            v.map { "\"" + $0.replacingOccurrences(of: "\"", with: "\"\"") + "\"" } ?? ""
          }.joined(separator: ",") + "\r\n"
        }
        var text = line(data.fields)
        for row in data.rows { text += line(row) }
        try text.write(to: url, atomically: true, encoding: .utf8)
        DispatchQueue.main.async { self.report("Exported \(data.rows.count) rows") }
      } catch { DispatchQueue.main.async { self.report(error.localizedDescription) } }
    }
  }
}
let app = NSApplication.shared
let workspace = Workspace()
app.setActivationPolicy(.regular)
app.delegate = workspace
app.run()
