import AppKit

let flame = NSColor(srgbRed: 1, green: 0.52, blue: 0.29, alpha: 1)
let cream = NSColor(srgbRed: 1, green: 0.94, blue: 0.86, alpha: 1)
let panelColor = paper
let canvas = NSColor.white

struct Draft {
  var title: String
  var sql: String
}

let recipes =
  demo
  ? [
    Draft(title: "All deliveries", sql: sample),
    Draft(
      title: "Failed deliveries",
      sql:
        "SELECT id, account, status, latency_ms, payload\nFROM deliveries\nWHERE status = 'failed'\nORDER BY id;"
    ),
    Draft(
      title: "Account health",
      sql:
        "SELECT account, count(*) AS total,\n  count(*) FILTER (WHERE status = 'failed') AS failed,\n  round(avg(latency_ms)) AS avg_ms\nFROM deliveries GROUP BY account ORDER BY failed DESC, account;"
    ),
    Draft(
      title: "Slowest events",
      sql:
        "SELECT id, account, latency_ms, payload ->> 'invoice' AS invoice\nFROM deliveries\nORDER BY latency_ms DESC, id LIMIT 100;"
    ),
    Draft(title: "One million rows", sql: "SELECT i AS id\nFROM generate_series(1, 1000000) AS i;"),
  ]
  : [
    Draft(title: "Connection", sql: "SELECT current_database(), current_user, version();"),
    Draft(
      title: "Database sizes",
      sql:
        "SELECT datname, pg_size_pretty(pg_database_size(datname)) AS size\nFROM pg_database WHERE has_database_privilege(datname,'CONNECT')\nORDER BY pg_database_size(datname) DESC;"
    ),
    Draft(
      title: "Table activity",
      sql:
        "SELECT schemaname, relname, n_live_tup, n_dead_tup, last_analyze\nFROM pg_stat_user_tables ORDER BY n_live_tup DESC;"
    ),
    Draft(
      title: "Index usage",
      sql:
        "SELECT schemaname, relname, indexrelname, idx_scan\nFROM pg_stat_user_indexes ORDER BY idx_scan DESC;"
    ),
  ]

func caption(_ title: String) -> NSTextField {
  let label = NSTextField(labelWithString: title)
  label.font = .systemFont(ofSize: 11, weight: .semibold)
  label.textColor = .secondaryLabelColor
  return label
}
extension Workspace {
  func sidebar() -> NSView {
    let rail = NSStackView()
    rail.orientation = .vertical
    rail.spacing = 4
    rail.alignment = .leading
    rail.edgeInsets = NSEdgeInsets(top: 15, left: 14, bottom: 14, right: 14)
    rail.wantsLayer = true
    rail.appearance = NSAppearance(named: .darkAqua)
    rail.layer?.backgroundColor =
      NSColor(srgbRed: 0.105, green: 0.11, blue: 0.125, alpha: 1).cgColor
    rail.widthAnchor.constraint(equalToConstant: 194).isActive = true
    func section(_ title: String) {
      let item = caption(title)
      rail.addArrangedSubview(item)
      rail.setCustomSpacing(9, after: item)
    }
    func button(_ title: String, _ icon: String, _ action: Selector) -> NSButton {
      let b = NSButton(title: "  " + title, target: self, action: action)
      b.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil)
      b.imagePosition = .imageLeading
      b.isBordered = false
      b.alignment = .left
      b.contentTintColor = NSColor(white: 0.87, alpha: 1)
      b.font = .systemFont(ofSize: 13, weight: .regular)
      b.heightAnchor.constraint(equalToConstant: 27).isActive = true
      b.widthAnchor.constraint(equalToConstant: 166).isActive = true
      rail.addArrangedSubview(b)
      return b
    }
    let logo = NSImageView()
    if let url = Bundle.main.url(forResource: "Sluice", withExtension: "icns") {
      logo.image = NSImage(contentsOf: url)
    }
    logo.widthAnchor.constraint(equalToConstant: 34).isActive = true
    logo.heightAnchor.constraint(equalToConstant: 34).isActive = true
    let brand = NSTextField(labelWithString: "Sluice")
    brand.font = .systemFont(ofSize: 21, weight: .bold)
    let mast = NSStackView(views: [logo, brand])
    rail.addArrangedSubview(mast)
    rail.setCustomSpacing(20, after: mast)
    section("Workspace")
    let new = button("New query", "plus.square", #selector(newDraft))
    new.keyEquivalent = "n"
    new.keyEquivalentModifierMask = .command
    let browse = button("Browse tables", "tablecells", #selector(tables))
    _ = browse
    let save = button("Save baseline…", "square.and.arrow.down", #selector(saveBaseline))
    save.keyEquivalent = "s"
    save.keyEquivalentModifierMask = .command
    let open = button("Open baseline…", "folder", #selector(openBaseline))
    open.keyEquivalent = "o"
    open.keyEquivalentModifierMask = .command
    rail.setCustomSpacing(18, after: open)
    section(demo ? "Examples" : "Query library")
    for (i, item) in recipes.enumerated() {
      let b = button(
        item.title, ["tray.full", "chart.bar", "square.stack", "clock", "bolt"][i],
        #selector(useRecipe))
      b.tag = i
      b.toolTip = item.sql
      if i == recipes.count - 1 { rail.setCustomSpacing(22, after: b) }
    }
    section("Recent")
    for i in 0..<3 {
      let b = button("", "clock.arrow.circlepath", #selector(recall))
      b.tag = i
      b.cell?.lineBreakMode = .byTruncatingTail
      b.isHidden = true
      b.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
      historyButtons.append(b)
    }
    let space = NSView()
    rail.addArrangedSubview(space)
    section("Elapsed  /  Packed size")
    metrics.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
    metrics.textColor = flame
    rail.addArrangedSubview(metrics)
    return rail
  }
  func remember(_ sql: String) {
    history.removeAll { $0 == sql }
    history.insert(sql, at: 0)
    history = Array(history.prefix(3))
    for (b, text) in zip(historyButtons, history) {
      b.isHidden = false
      b.title = "  " + String(text.replacingOccurrences(of: "\n", with: " ").prefix(19))
      b.toolTip = text
    }
  }
  func switchDraft(_ i: Int) {
    drafts[currentDraft].sql = editor.string
    currentDraft = i
    draftMenu.removeAllItems()
    for (j, item) in drafts.enumerated() { draftMenu.addItem(withTitle: "\(j+1)   \(item.title)") }
    draftMenu.selectItem(at: i)
    editor.string = drafts[i].sql
    editor.undoManager?.removeAllActions(withTarget: editor)
    editor.setSelectedRange(NSRange(location: 0, length: 0))
    highlight()
    window.makeFirstResponder(editor)
  }
  func addDraft(_ item: Draft) {
    if item.sql != "",
      let i = drafts.indices.first(where: {
        ($0 == currentDraft ? editor.string : drafts[$0].sql) == item.sql
      })
    {
      switchDraft(i)
    } else {
      drafts.append(item)
      switchDraft(drafts.count - 1)
    }
  }
  @objc func selectDraft() { switchDraft(draftMenu.indexOfSelectedItem) }
  @objc func newDraft() { addDraft(Draft(title: "Untitled", sql: "")) }
  @objc func recall(_ sender: NSButton) {
    addDraft(Draft(title: "History", sql: history[sender.tag]))
  }
  @objc func useRecipe(_ sender: NSButton) {
    guard task == nil else { return }
    let item = recipes[sender.tag]
    addDraft(item)
    if demo {
      if snapshot != nil && pinnedSQL == sample && item.sql == sample { togglePin() }
      runSQL(item.sql, label: item.title)
    }
  }
  @objc func flipInspector() {
    inspectorPane.isHidden.toggle()
    gridWidth.constant = inspectorPane.isHidden ? 0 : -248
  }
  @objc func jump() {
    guard let n = Int(jumpField.stringValue), n > 0, n <= visible.rows.count else {
      report("Enter a row between 1 and \(visible.rows.count).")
      return
    }
    table.scrollRowToVisible(n - 1)
    table.selectRowIndexes([n - 1], byExtendingSelection: false)
    window.makeFirstResponder(table)
  }
}

final class ResultTable: NSTableView {
  var copySelection: (() -> Void)?
  @objc func copy(_ sender: Any?) { copySelection?() }
}
