import AppKit

let env = ProcessInfo.processInfo.environment
let demo = env["SluiceDemo"] == "1"
let sample = "SELECT id, account, status, latency_ms, payload\nFROM deliveries\nORDER BY id;"
let retrySQL = """
  SELECT id, account,
         CASE WHEN status = 'failed' AND id % 5 <> 0 THEN 'delivered'
              ELSE status END AS status,
         latency_ms, payload
  FROM deliveries ORDER BY id;
  """

final class Workspace: NSObject, NSTextViewDelegate, NSApplicationDelegate, NSTableViewDataSource,
  NSTableViewDelegate
{
  let window = NSWindow(
    contentRect: NSRect(x: 0, y: 0, width: 1280, height: 810),
    styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
  let draftMenu = NSPopUpButton()
  var drafts = [recipes[0]]
  var currentDraft = 0
  var history = [String]()
  var historyButtons = [NSButton]()
  let metrics = NSTextField(labelWithString: "—")
  let jumpField = NSTextField()
  var gridWidth: NSLayoutConstraint!
  let breakdown = NSStackView()
  var profileColumn = 0
  var groups = [(value: String?, count: Int)]()
  var match: Match?
  let inspectorPane = NSStackView()
  let table = ResultTable()
  let editor = NSTextView()
  let inspector = NSTextView()
  let status = NSTextField(labelWithString: "Ready")
  let host = NSTextField(string: env["PGHOST"] ?? "localhost")
  let port = NSTextField(string: env["PGPORT"] ?? "5432")
  let user = NSTextField(string: env["PGUSER"] ?? NSUserName())
  let db = NSTextField(string: env["PGDATABASE"] ?? "postgres")
  let password = NSSecureTextField()
  let profiles = NSPopUpButton()
  var store = ProfileStore(defaults: .standard)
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
  var endpoint = [String]()
  var catalog = false
  var context = ""
  let work = OperationQueue()
  var lastSQL = ""
  var generation = 0
  var welcome = demo && !CommandLine.arguments.contains("--check")
  var changes: Changes?
  var runDate = Date(), pinnedDate = Date()
  var pinnedSQL = ""
  let keyMenu = NSPopUpButton()
  let categories = NSPopUpButton()
  let deltaLabel = caption("")
  let reviewBar = NSStackView()
  let provenance = caption("")
  var kind: Changes.Kind?
  var flowColumn: Int?
  var activeFlow: Transition?
  var flows = [(Transition, Int)]()
  let flowField = NSPopUpButton()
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
      ("Window", [("Close", "performClose:", "w"), ("Minimize", "performMiniaturize:", "m")]),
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
    window.minSize = NSSize(width: 1130, height: 720)
    let root = NSStackView()
    root.orientation = .vertical
    root.spacing = 9
    root.edgeInsets = NSEdgeInsets(top: 12, left: 16, bottom: 10, right: 16)
    let shell = NSStackView()
    shell.orientation = .vertical
    shell.spacing = 0
    shell.edgeInsets = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)
    window.contentView = shell
    shell.wantsLayer = true
    shell.layer?.backgroundColor = canvas.cgColor
    let body = NSStackView(views: [sidebar(), root])
    body.alignment = .height
    body.spacing = 0
    root.widthAnchor.constraint(equalTo: body.widthAnchor, constant: -194).isActive = true
    shell.addArrangedSubview(body)
    body.widthAnchor.constraint(equalTo: shell.widthAnchor, constant: 0).isActive = true
    root.wantsLayer = true
    root.layer?.backgroundColor = canvas.cgColor
    window.appearance = NSAppearance(named: .aqua)
    window.backgroundColor = canvas
    window.titlebarAppearsTransparent = true
    func add(_ v: NSView) {
      root.addArrangedSubview(v)
      v.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -32).isActive = true
    }
    func line(_ views: [NSView]) {
      let stack = NSStackView(views: views)
      stack.spacing = 8
      stack.distribution = .fill
      add(stack)
    }
    func button(_ title: String, _ action: Selector) -> NSButton {
      NSButton(title: title, target: self, action: action)
    }
    let badge = NSTextField(labelWithString: "Read only")
    badge.textColor = pine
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
    do {
      let title = NSTextField(labelWithString: demo ? "Webhook deliveries" : "PostgreSQL workspace")
      title.font = .systemFont(ofSize: 15, weight: .semibold)
      if let url = Bundle.main.url(forResource: "Sluice", withExtension: "icns"),
        let image = NSImage(contentsOf: url)
      {
        NSApp.applicationIconImage = image
      }
      if demo {
        line([title, NSView(), caption("Local demo   /   PostgreSQL 17"), badge])
      } else {
        loadProfiles()
        profiles.widthAnchor.constraint(equalToConstant: 200).isActive = true
        line([
          profiles, button("Save connection…", #selector(saveProfile)),
          button("Forget", #selector(removeProfile)), NSView(), caption("PostgreSQL"), badge,
        ])
        for field in [host, port, user, db] {
          NotificationCenter.default.addObserver(
            self, selector: #selector(editedConnection), name: NSControl.textDidChangeNotification,
            object: field)
        }
      }
      let divider = NSBox()
      divider.boxType = .separator
      add(divider)
    }
    if !demo { line(Array(connections.dropFirst())) }
    func pane(_ view: NSView) -> NSScrollView {
      let s = NSScrollView()
      s.hasVerticalScroller = true
      s.borderType = .noBorder
      s.wantsLayer = true
      s.layer?.cornerRadius = 0
      s.layer?.masksToBounds = true
      s.backgroundColor = panelColor
      if let t = view as? NSTextView {
        t.backgroundColor = panelColor
        t.textColor = ink
        t.insertionPointColor = flame
        t.isRichText = false
        t.font = .monospacedSystemFont(ofSize: 14, weight: .regular)
        t.textContainerInset = NSSize(width: 12, height: 12)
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
    editor.delegate = self
    highlight()
    sql.heightAnchor.constraint(equalToConstant: 112).isActive = true
    draftMenu.target = self
    draftMenu.action = #selector(selectDraft)
    draftMenu.widthAnchor.constraint(equalToConstant: 215).isActive = true
    switchDraft(0)
    let inspect = button("Inspector", #selector(flipInspector))
    line([
      draftMenu, button("+", #selector(newDraft)), NSView(), caption("Match by"), keyMenu, inspect,
      run,
    ])
    keyMenu.target = self
    keyMenu.action = #selector(changeKey)
    keyMenu.widthAnchor.constraint(equalToConstant: 124).isActive = true
    keyMenu.isEnabled = false
    add(sql)
    for b in [run, pin, compare] { b.target = self }
    pin.toolTip =
      "Keep the entire query result in memory. Choose a unique first column for comparison."
    compare.toolTip = "Compare by the selected key against the pinned result."
    run.keyEquivalent = "\r"
    run.keyEquivalentModifierMask = .command
    run.bezelColor = ink
    pin.isEnabled = false
    compare.isEnabled = false
    filter.placeholderString = "Filter loaded rows"
    filter.target = self
    filter.action = #selector(refresh)
    filter.toolTip = "Search the loaded result. Click a column header for its most common values."
    filter.sendsSearchStringImmediately = true
    filter.widthAnchor.constraint(equalToConstant: 190).isActive = true
    var buttons: [NSView] = [pin, compare]
    if demo { buttons += [button("Simulate retry", #selector(retry))] }
    jumpField.placeholderString = "Go to row"
    jumpField.target = self
    jumpField.action = #selector(jump)
    jumpField.widthAnchor.constraint(equalToConstant: 90).isActive = true
    jumpField.bezelStyle = .roundedBezel
    let tools =
      buttons + [
        NSView(), jumpField, filter, button("Copy rows", #selector(copyRows)),
        button("CSV…", #selector(exportCSV)),
      ]
    for case let b as NSButton in tools {
      b.isBordered = false
      b.imagePosition = .imageLeading
      b.image = NSImage(
        systemSymbolName: b === pin
          ? "pin"
          : b === compare
            ? "arrow.left.arrow.right"
            : b.title.contains("retry")
              ? "arrow.clockwise" : b.title.contains("CSV") ? "square.and.arrow.up" : "doc.on.doc",
        accessibilityDescription: nil)
      b.contentTintColor = ink
      b.font = .systemFont(ofSize: 13, weight: .medium)
    }
    run.bezelStyle = .push
    run.bezelColor = ink
    line(tools)
    categories.target = self
    categories.action = #selector(selectKind)
    reviewBar.addArrangedSubview(categories)
    reviewBar.addArrangedSubview(deltaLabel)
    reviewBar.addArrangedSubview(NSView())
    reviewBar.addArrangedSubview(provenance)
    flowField.widthAnchor.constraint(equalToConstant: 210).isActive = true
    reviewBar.isHidden = true
    add(reviewBar)
    work.maxConcurrentOperationCount = 1
    table.copySelection = { [weak self] in self?.copyRows() }
    table.target = self
    table.doubleAction = #selector(openTable)
    table.delegate = self
    table.dataSource = self
    table.usesAlternatingRowBackgroundColors = false
    table.backgroundColor = .white
    table.gridStyleMask = .solidHorizontalGridLineMask
    table.gridColor = rule
    table.allowsMultipleSelection = true
    table.allowsColumnReordering = false
    table.rowHeight = 28
    table.columnAutoresizingStyle = .noColumnAutoresizing
    let grid = pane(table)
    grid.backgroundColor = .white
    table.headerView?.frame.size.height = 26
    grid.hasHorizontalScroller = true
    inspector.isEditable = false
    inspector.string = "Select a row to inspect its values."
    let detail = pane(inspector)
    inspectorPane.orientation = .vertical
    inspectorPane.alignment = .width
    breakdown.orientation = .vertical
    breakdown.edgeInsets = NSEdgeInsets(top: 12, left: 10, bottom: 14, right: 10)
    breakdown.spacing = 6
    breakdown.wantsLayer = true
    breakdown.layer?.backgroundColor = panelColor.cgColor
    breakdown.layer?.cornerRadius = 0
    breakdown.isHidden = true
    inspectorPane.addArrangedSubview(breakdown)
    inspectorPane.addArrangedSubview(detail)
    inspectorPane.widthAnchor.constraint(equalToConstant: 240).isActive = true
    detail.widthAnchor.constraint(equalToConstant: 240).isActive = true
    let middle = NSStackView(views: [grid, inspectorPane])
    middle.alignment = .height
    grid.setContentHuggingPriority(.init(1), for: .horizontal)
    middle.distribution = .fill
    add(middle)
    gridWidth = grid.widthAnchor.constraint(equalTo: middle.widthAnchor, constant: -248)
    gridWidth.isActive = true
    status.font = .monospacedSystemFont(ofSize: 11, weight: .medium)
    status.textColor = .secondaryLabelColor
    status.lineBreakMode = .byTruncatingTail
    status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    add(status)
    window.setContentSize(NSSize(width: 1280, height: 810))
    window.center()
    window.makeKeyAndOrderFront(nil)
    window.makeFirstResponder(editor)
    NSApp.activate(ignoringOtherApps: true)
    if !demo && CommandLine.arguments.contains("--check-client") && env["SluiceTestClient"] == "1" {
      checkClient()
    }
    if demo {
      execute()
      if CommandLine.arguments.contains("--check") { checkDemo() }
      if CommandLine.arguments.contains("--check-welcome") { checkWelcome() }
    }
  }

  func textDidChange(_ notification: Notification) { highlight() }
  func highlight() {
    guard let layout = editor.layoutManager else { return }
    let range = NSRange(location: 0, length: (editor.string as NSString).length)
    layout.removeTemporaryAttribute(.foregroundColor, forCharacterRange: range)
    guard range.length < 50000 else { return }
    let regex = try! NSRegularExpression(
      pattern:
        #"(?i)--[^\n]*|'(?:''|[^'])*'|\b(select|from|where|and|or|join|inner|outer|left|right|on|as|order|by|asc|desc|limit|group|having|case|when|then|else|end|with|distinct|offset|null|is|not|true|false|union|all)\b"#
    )
    for match in regex.matches(in: editor.string, range: range) {
      let text = (editor.string as NSString).substring(with: match.range)
      let color: NSColor =
        text.hasPrefix("--")
        ? .secondaryLabelColor : text.hasPrefix("'") ? pine : violet
      layout.addTemporaryAttribute(.foregroundColor, value: color, forCharacterRange: match.range)
    }
  }
  @objc func openTable() {
    guard task == nil, catalog, visible.rows.indices.contains(table.clickedRow) else { return }
    guard activeEndpoint == endpoint else {
      report("Connection changed. Refresh Tables first.")
      return
    }
    let row = visible.rows[table.clickedRow]
    guard row.count == 3, let schema = row[0], let name = row[1] else { return }
    func quote(_ s: String) -> String {
      "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
    runSQL(
      "SELECT * FROM \(quote(schema)).\(quote(name)) LIMIT 500",
      label: "\(schema).\(name) · first 500")
  }
  var activeEndpoint: [String] {
    [host.stringValue, port.stringValue, user.stringValue, db.stringValue]
  }
  @objc func tables() {
    guard task == nil else { return }
    runSQL(
      "SELECT table_schema, table_name, table_type FROM information_schema.tables WHERE table_schema NOT IN ('pg_catalog','information_schema') ORDER BY 1,2;",
      label: "Tables · double-click to browse", isCatalog: true
    )
  }
  @objc func retry() {
    guard task == nil else { return }
    if snapshot == nil {
      guard lastSQL == sample, result.error == nil, !result.fields.isEmpty else {
        report("Run All deliveries first.")
        return
      }
      togglePin()
    }
    addDraft(Draft(title: "Retry preview", sql: retrySQL))
    runSQL(retrySQL, label: "Simulated retry")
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
    runSQL(sql)
  }
  func runSQL(_ sql: String, label: String = "", isCatalog: Bool = false) {
    guard !activeEndpoint.contains(""), !sql.utf8.contains(0) else {
      report("Check connection fields and SQL.")
      return
    }
    resetScope()
    changes = nil
    keyMenu.isEnabled = false
    catalog = isCatalog
    context = label.isEmpty ? "Query \(currentDraft+1)" : label
    match = nil
    lastSQL = sql
    remember(sql)
    metrics.stringValue = "Running…"
    work.cancelAllOperations()
    let query = Query()
    task = query
    for field in [host, user, port, db, password] { field.isEditable = false }
    profiles.isEnabled = false
    filter.isEnabled = false
    generation += 1
    let connection = config
    if endpoint != activeEndpoint {
      endpoint = activeEndpoint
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
      let data = query.run(
        connection, sql,
        preview: { batch in
          DispatchQueue.main.async {
            self.display(batch)

          }
        }
      ) { count in
        DispatchQueue.main.async { self.report("Loading \(count.formatted()) rows…") }
      }
      DispatchQueue.main.async {
        self.task = nil
        for field in [self.host, self.user, self.port, self.db, self.password] {
          field.isEditable = true
        }
        self.profiles.isEnabled = true
        self.filter.isEnabled = true
        self.run.title = "Run   ⌘↩"
        self.profileColumn = data.fields.firstIndex(of: "status") ?? 0
        self.result = data
        self.runDate = Date()
        if self.snapshot == nil {
          self.configureKeys(data.fields)
        } else {
          self.keyMenu.isEnabled = true
        }
        let elapsed = Int(Date().timeIntervalSince(start) * 1000)
        self.metrics.stringValue = String(
          format: "%d ms  ·  %.1f MB", elapsed, Double(data.bytes) / 1_000_000)
        self.metrics.toolTip = "Elapsed time including connection · packed result size"
        self.pin.isEnabled = self.snapshot != nil || data.error == nil
        self.compare.isEnabled = self.snapshot != nil && data.error == nil
        if self.compare.isEnabled && (identical(sql, self.pinnedSQL) || (demo && sql == retrySQL)) {
          self.toggleDiff()
          return
        }
        if self.welcome && sql == sample && data.error == nil {
          self.welcome = false
          self.retry()
          return
        }
        self.refresh()
        if demo && sql == sample && data.rows.count > 6 {
          self.table.selectRowIndexes([6], byExtendingSelection: false)
        }
        self.report(
          "\(self.status.stringValue)    ·    \(Int(Date().timeIntervalSince(start)*1000)) ms")
      }
    }
  }
  @objc func togglePin() {
    match = nil
    resetScope()
    changes = nil
    snapshot = snapshot == nil ? result : nil
    if snapshot != nil {
      pinnedSQL = lastSQL
      pinnedDate = runDate
    } else {
      configureKeys(result.fields)
    }
    pin.title = snapshot == nil ? "Pin result" : "Unpin"
    compare.isEnabled = snapshot != nil && result.error == nil
    showingDiff = false
    compare.title = "Compare"
    refresh()
  }
  @objc func toggleDiff() {
    catalog = false
    match = nil
    profileColumn = 0
    resetScope()
    showingDiff.toggle()
    compare.title = showingDiff ? "All rows" : "Compare"
    refresh()
  }
  @objc func refresh() {
    generation += 1
    work.cancelAllOperations()
    let version = generation
    let data = result
    let old = snapshot
    let diff = showingDiff
    let search = filter.stringValue
    let exact = match
    let cache = changes
    let key = keyMenu.indexOfSelectedItem
    let selectedKind = kind
    let selectedFlow = activeFlow
    let column =
      flowColumn ?? data.fields.firstIndex(of: "status") ?? data.fields.indices.first(where: {
        $0 != key
      }) ?? 0
    let cachedFlows = flows
    if !diff && search.isEmpty && exact == nil {
      display(data)
      return
    }
    report("Working…")
    let operation = BlockOperation()
    operation.addExecutionBlock { [weak operation] in
      guard let operation else { return }
      let output: ResultSet
      do {
        var rows = data
        if diff, let old {
          let delta = try cache ?? Changes(old, data, key: key, operation: operation)
          guard delta.fields.indices.contains(column) else {
            throw Failure("Choose a valid field.")
          }
          let distribution =
            cachedFlows.isEmpty ? delta.flows(column, operation: operation) : cachedFlows
          if let selectedFlow {
            rows = ResultSet(fields: ["Change"] + delta.fields)
            rows.rows.changes = delta
            rows.rows.selection = delta.pairs.indices.filter {
              delta.flow($0, column) == selectedFlow
            }
          } else {
            rows = delta.view(kind: selectedKind)
          }
          DispatchQueue.main.async {
            if self.generation == version {
              self.changes = delta
              self.flowColumn = column
              self.flows = distribution
            }
          }
        }
        if !search.isEmpty || exact != nil {
          rows.rows.selection = rows.rows.matching(search, exact: exact, operation: operation)
        }
        output = rows
      } catch { output = ResultSet(error: error.localizedDescription) }
      DispatchQueue.main.async { if self.generation == version { self.display(output) } }
    }
    work.addOperation(operation)
  }
  func display(_ data: ResultSet) {
    table.deselectAll(nil)
    let changed = data.fields != visible.fields
    visible = data
    if changed {
      for c in table.tableColumns { table.removeTableColumn(c) }
      for (i, title) in data.fields.enumerated() {
        let c = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(String(i)))
        c.headerCell = Heading(textCell: title)
        c.title = title
        c.width =
          title == "id"
          ? 62 : title == "payload" ? 330 : title == "status" && showingDiff ? 180 : 112
        if title == "version" { c.width = 415 }
        c.width = max(c.width, min(210, CGFloat(title.count) * 8 + 24))
        table.addTableColumn(c)
      }
    }
    table.reloadData()
    updateReview()
    renderProfile()
    inspector.string = data.error ?? "Select a row to inspect its values."
    var info = [context, "\(data.rows.count.formatted()) rows", demo ? "Local demo" : source]
    if data.rows.count == 1 { info[1] = "1 row" }
    if showingDiff {
      info[0] = activeFlow?.title ?? kind?.title ?? "Changed, added and removed"
      if data.rows.count > 0 { table.selectRowIndexes([0], byExtendingSelection: false) }
    }
    if snapshot != nil { info.append("Pinned") }
    if let match, data.fields.indices.contains(match.column) {
      info.append("\(data.fields[match.column]) = \(match.value ?? "NULL")")
    }
    report(data.error ?? info.filter { !$0.isEmpty }.joined(separator: "    ·    "))
    status.toolTip = data.error ?? lastSQL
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
    let value = visible.rows.value(row, i)
    cell.toolTip = nil
    cell.stringValue = value ?? "NULL"
    cell.textColor = value == nil ? .secondaryLabelColor : .labelColor
    if showingDiff && i == 0 {
      cell.textColor =
        value == "Added"
        ? pine : value == "Removed" ? brick : value == "Changed" ? violet : .secondaryLabelColor
    }
    if visible.fields[i] == "status" {
      cell.textColor =
        [
          "failed": brick, "pending": .systemBrown,
          "delivered": pine,
        ][
          value ?? ""] ?? .labelColor
    }
    if let delta = visible.rows.changes {
      let position = visible.rows.selection?[row] ?? row
      if delta.changed(position, i), let old = delta.pairs[position].old {
        let was = displayValue(delta.before.value(old, i - 1))
        cell.stringValue = was + " → " + displayValue(value)
        let phrase = NSMutableAttributedString(
          string: cell.stringValue, attributes: [.font: cell.font!, .foregroundColor: pine])
        phrase.addAttribute(
          .foregroundColor, value: brick,
          range: NSRange(location: 0, length: (was as NSString).length))
        cell.attributedStringValue = phrase
        cell.toolTip = cell.stringValue
      } else {
        cell.toolTip = nil
      }
    }
    return cell
  }
  func tableViewSelectionDidChange(_ notification: Notification) {
    let i = table.selectedRow
    guard visible.rows.indices.contains(i) else { return }
    var summary = ""
    var skip = Set<Int>()
    if let delta = visible.rows.changes {
      let position = visible.rows.selection?[i] ?? i
      if let old = delta.pairs[position].old {
        for c in delta.fields.indices where delta.changed(position, c + 1) {
          skip.insert(c + 1)
          summary +=
            delta.fields[c] + "\n− " + displayValue(delta.before.value(old, c)) + "\n+ "
            + displayValue(delta.value(position, c + 1)) + "\n\n"
        }
      }
    }
    inspector.string =
      summary
      + zip(visible.fields, visible.rows[i]).enumerated().compactMap { j, pair -> String? in
        if skip.contains(j) { return nil }
        let (field, value) = pair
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
    inspector.textColor = ink
    inspector.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
    for name in visible.fields {
      let range = (inspector.string as NSString).range(of: name + "\n")
      if range.location != NSNotFound {
        inspector.textStorage?.addAttribute(
          .foregroundColor, value: violet, range: range)
      }
    }
    for line in summary.components(separatedBy: "\n")
    where line.hasPrefix("− ") || line.hasPrefix("+ ") {
      let r = (inspector.string as NSString).range(of: line)
      if r.location != NSNotFound {
        inspector.textStorage?.addAttribute(
          .foregroundColor, value: line.hasPrefix("+") ? pine : brick, range: r)
      }
    }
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
    guard task == nil, !visible.fields.isEmpty else {
      report("Wait for a result before exporting.")
      return
    }
    let panel = NSSavePanel()
    panel.nameFieldStringValue = "results.csv"
    let exportData = visible
    guard panel.runModal() == .OK, let url = panel.url else { return }
    let data = exportData
    DispatchQueue.global().async {
      do {
        try data.export(to: url)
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
