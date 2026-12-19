import AppKit

func stamp(_ date: Date) -> String { date.formatted(date: .abbreviated, time: .shortened) }
struct Transition: Hashable {
  let from: Data?
  let to: Data?
  func label(_ value: Data?) -> String {
    guard let value else { return "NULL" }
    return value.isEmpty ? "''" : String(decoding: value, as: UTF8.self)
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
    reviewBar.isHidden = !showingDiff
    if !showingDiff { return }
    guard let changes = visible.rows.changes else { return }
    let counts = changes.counts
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
    breakdown.addArrangedSubview(caption("Value transitions"))
    breakdown.addArrangedSubview(flowField)
    if flows.isEmpty {
      breakdown.addArrangedSubview(caption("Choose a short categorical field"))
    }
    for (i, pair) in flows.prefix(5).enumerated() {
      let b = NSButton(title: pair.0.title, target: self, action: #selector(selectFlow))
      b.tag = i
      b.alignment = .left
      b.isBordered = false
      b.contentTintColor = activeFlow == pair.0 ? violet : ink
      b.font = .systemFont(ofSize: 12, weight: .medium)
      b.cell?.lineBreakMode = .byTruncatingTail
      b.toolTip = pair.0.title + " · Click to isolate, click again to clear"
      b.widthAnchor.constraint(equalToConstant: 156).isActive = true
      let qty = caption(pair.1.formatted())
      qty.textColor = .labelColor
      let r = NSStackView(views: [b, NSView(), qty])
      r.widthAnchor.constraint(equalToConstant: 216).isActive = true
      breakdown.addArrangedSubview(r)
      let bar=NSView()
      bar.wantsLayer=true
      bar.layer?.backgroundColor=(pair.0.from != pair.0.to ? pine : pair.0.title=="Still failed" ? brick : NSColor.gray).cgColor
      bar.heightAnchor.constraint(equalToConstant:3).isActive=true
      bar.widthAnchor.constraint(equalToConstant:max(2,216*CGFloat(pair.1)/CGFloat(max(delta.pairs.count,1)))).isActive=true
      let track=NSStackView(views:[bar,NSView()])
      track.spacing=0
      track.widthAnchor.constraint(equalToConstant:216).isActive=true
      breakdown.addArrangedSubview(track)
    }
    breakdown.addArrangedSubview(caption("Matched keys · top five transitions"))
  }
}
