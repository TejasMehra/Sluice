import AppKit

func stamp(_ date: Date) -> String { date.formatted(date: .abbreviated, time: .shortened) }
func displayValue(_ value: String?) -> String {
  guard let value else { return "NULL" }
  if value.isEmpty { return "''" }
  if value == "NULL" || value == "''" { return "“" + value + "”" }
  return value
}
struct Transition: Hashable {
  let from: Data?
  let to: Data?
  func label(_ value: Data?) -> String {
    guard let value else { return "NULL" }
    return displayValue(String(decoding: value, as: UTF8.self))
  }
  var title: String { from == to ? "Still " + label(to) : label(from) + " → " + label(to) }
}
extension Changes {
  func flow(_ i: Int, _ column: Int) -> Transition? {
    let p = pairs[i]
    guard let old = p.old, let new = p.new else { return nil }
    let a = before.value(old, column)
    let b = after.value(new, column)
    guard (a?.utf8.count ?? 0) <= 64, (b?.utf8.count ?? 0) <= 64 else { return nil }
    return Transition(from: a.map { Data($0.utf8) }, to: b.map { Data($0.utf8) })
  }
  func flows(_ column: Int, operation: Operation) -> [(Transition, Int)] {
    var counts = [Transition: Int]()
    for i in pairs.indices {
      if i % 1024 == 0 && operation.isCancelled { return [] }
      if let t = flow(i, column) {
        counts[t, default: 0] += 1
      } else if pairs[i].old != nil && pairs[i].new != nil {
        return []
      }
      if counts.count > 32 { return [] }
    }
    return counts.sorted {
      $0.value == $1.value ? $0.key.title < $1.key.title : $0.value > $1.value
    }
  }
}

extension Workspace {
  func configureKeys(_ fields: [String], selected: Int = 0) {
    keyMenu.removeAllItems()
    for (i, name) in fields.enumerated() { keyMenu.addItem(withTitle: "\(i+1)  \(name)") }
    if fields.indices.contains(selected) { keyMenu.selectItem(at: selected) }
    keyMenu.isEnabled = !fields.isEmpty
  }
  func updateReview() {
    reviewBar.isHidden = !showingDiff || visible.rows.changes == nil
    if !showingDiff { return }
    guard let changes = visible.rows.changes else { return }
    let counts = changes.counts
    let delta = changes.columnCounts.enumerated().filter { $0.element > 0 }
    deltaLabel.stringValue =
      delta.count == 1
      ? "\(delta[0].element.formatted()) edits in \(changes.fields[delta[0].offset])"
      : "\(delta.count) fields changed"
    deltaLabel.toolTip = delta.map { "\(changes.fields[$0.offset])   \($0.element.formatted())" }
      .joined(separator: "\n")
    categories.removeAllItems()
    categories.addItem(withTitle: "All changes  ·  \(counts.prefix(3).reduce(0,+).formatted())")
    for kind in Changes.Kind.allCases {
      categories.addItem(withTitle: "\(kind.title)  ·  \(counts[kind.rawValue].formatted())")
    }
    categories.selectItem(at: kind.map { $0.rawValue + 1 } ?? 0)
    let old = stamp(pinnedDate)
    provenance.stringValue =
      old + "   →   " + stamp(runDate)
      + (identical(lastSQL, pinnedSQL) ? "" : "    ·    SQL differs")
    provenance.toolTip = "Baseline\n" + pinnedSQL + "\n\nCurrent\n" + lastSQL
  }
  @objc func changeKey() {
    changes = nil
    resetScope()
    if showingDiff { refresh() }
  }
  @objc func selectKind() {
    kind = Changes.Kind(rawValue: categories.indexOfSelectedItem - 1)
    activeFlow = nil
    match = nil
    filter.stringValue = ""
    refresh()
  }
  func resetScope() {
    kind = nil
    activeFlow = nil
    match = nil
    flowColumn = nil
    flows = []
  }
  @objc func changeFlowColumn() {
    flowColumn = flowField.indexOfSelectedItem
    activeFlow = nil
    kind = nil
    match = nil
    flows = []
    refresh()
  }
  @objc func selectFlow(_ sender: NSButton) {
    guard sender.tag < flows.count else { return }
    let item = flows[sender.tag].0
    activeFlow = activeFlow == item ? nil : item
    kind = nil
    match = nil
    filter.stringValue = ""
    refresh()
  }
  func reviewPanel(_ delta: Changes) {
    let field = flowColumn ?? 0
    flowField.removeAllItems()
    for (j, title) in delta.fields.enumerated() { flowField.addItem(withTitle: "\(j+1)  \(title)") }
    flowField.selectItem(at: field)
    flowField.target = self
    flowField.action = #selector(changeFlowColumn)
    breakdown.addArrangedSubview(caption("Before                           After"))
    breakdown.addArrangedSubview(flowField)
    if flows.isEmpty {
      breakdown.addArrangedSubview(caption("Choose a short categorical field"))
    }
    if (1...5).contains(flows.count) {
      let map = FlowMap()
      map.entries = flows
      map.selected = activeFlow
      map.widthAnchor.constraint(equalToConstant: 212).isActive = true
      map.heightAnchor.constraint(equalToConstant: 86).isActive = true
      map.choose = { [weak self] i in
        let b = NSButton()
        b.tag = i
        self?.selectFlow(b)
      }
      map.toolTip = "Matched rows only · click a band to filter"
      breakdown.addArrangedSubview(map)
    }
    for (i, pair) in flows.prefix(5).enumerated() {
      let b = NSButton(title: pair.0.title, target: self, action: #selector(selectFlow))
      b.tag = i
      b.title = (activeFlow == pair.0 ? "×  " : "") + pair.0.title
      b.alignment = .left
      b.isBordered = false
      b.contentTintColor = activeFlow == pair.0 ? violet : pair.0.from != pair.0.to ? pine : ink
      b.font = .systemFont(ofSize: 12, weight: .medium)
      b.cell?.lineBreakMode = .byTruncatingTail
      b.toolTip = pair.0.title + " · Click to isolate, click again to clear"
      b.widthAnchor.constraint(equalToConstant: 156).isActive = true
      let qty = caption(pair.1.formatted())
      qty.textColor = .labelColor
      let r = NSStackView(views: [b, NSView(), qty])
      r.widthAnchor.constraint(equalToConstant: 216).isActive = true
      breakdown.addArrangedSubview(r)
    }
    breakdown.addArrangedSubview(
      caption(flows.count > 5 ? "Matched keys · top five" : "Matched keys · select to filter"))
  }
}
