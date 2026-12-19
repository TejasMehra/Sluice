import AppKit

struct Match {
  let column: Int
  let value: String?
}

// Count a bounded prefix. Wide values can make a row-count-only bound expensive.
struct Profile {
  var sample = 0
  var groups = [(value: String?, count: Int)]()
  init(_ rows: Rows, column: Int) {
    var counts = [Data?: Int]()
    var budget = 2_000_000
    for i in rows.indices.prefix(10000) {
      let value = rows.value(i, column)
      budget -= value?.utf8.count ?? 0
      if budget < 0 { break }
      let bytes = value.map { Data($0.utf8) }
      counts[bytes, default: 0] += 1
      sample += 1
    }
    groups = counts.map { ($0.key.map { String(decoding: $0, as: UTF8.self) }, $0.value) }
      .sorted { a, b in a.1 == b.1 ? (a.0 ?? "") < (b.0 ?? "") : a.1 > b.1 }
    if groups.count > 4 { groups = Array(groups.prefix(4)) }
  }
}

extension Workspace {
  func tableView(_ tableView: NSTableView, didClick tableColumn: NSTableColumn) {
    guard task == nil, let index = Int(tableColumn.identifier.rawValue) else { return }
    if inspectorPane.isHidden { flipInspector() }
    if showingDiff {
      if index > 0 {
        flowField.selectItem(at: index - 1)
        changeFlowColumn()
      }
      return
    }
    profileColumn = index
    renderProfile()
  }
  @objc func chooseGroup(_ sender: NSButton) {
    guard task == nil else { return }
    if sender.tag < 0 {
      match = nil
    } else {
      match = Match(column: profileColumn, value: groups[sender.tag].value)
    }
    refresh()
  }
  func renderProfile() {
    for view in breakdown.arrangedSubviews {
      breakdown.removeArrangedSubview(view)
      view.removeFromSuperview()
    }
    breakdown.isHidden = task != nil || visible.fields.isEmpty
    guard !breakdown.isHidden else { return }
    if let delta = visible.rows.changes {
      reviewPanel(delta)
      return
    }
    if !visible.fields.indices.contains(profileColumn) { profileColumn = 0 }
    let header = caption("    " + String(visible.fields[profileColumn].uppercased().prefix(20)))
    header.toolTip = "Click a column header to see its most common values."
    let profile = Profile(visible.rows, column: profileColumn)
    groups = profile.groups
    let count = caption(
      profile.sample < visible.rows.count
        ? "First \(profile.sample.formatted())" : "\(profile.sample.formatted()) rows")
    let top = NSStackView(views: [header, NSView(), count])
    top.widthAnchor.constraint(equalToConstant: 220).isActive = true
    breakdown.addArrangedSubview(top)
    if let match {
      let clear = NSButton(
        title: "×  Clear \(visible.fields[match.column]) filter", target: self,
        action: #selector(chooseGroup))
      clear.tag = -1
      clear.widthAnchor.constraint(lessThanOrEqualToConstant: 216).isActive = true
      breakdown.addArrangedSubview(clear)
    }
    for (i, item) in groups.enumerated() {
      let label = item.value.map { $0.isEmpty ? "(empty)" : String($0.prefix(18)) } ?? "NULL"
      let button = NSButton(title: " " + label, target: self, action: #selector(chooseGroup))
      button.tag = i
      button.isBordered = false
      button.alignment = .left
      button.font = .monospacedSystemFont(ofSize: 12, weight: .medium)
      button.toolTip = "Filter to this exact value"
      button.widthAnchor.constraint(equalToConstant: 147).isActive = true
      let qty = caption(item.count.formatted())
      qty.textColor = cream
      let row = NSStackView(views: [button, NSView(), qty])
      row.widthAnchor.constraint(equalToConstant: 212).isActive = true
      let bar = NSView()
      bar.wantsLayer = true
      bar.layer?.backgroundColor =
        [flame, NSColor.systemYellow, NSColor.systemPink, cream][i].cgColor
      bar.layer?.cornerRadius = 2
      bar.heightAnchor.constraint(equalToConstant: 4).isActive = true
      bar.widthAnchor.constraint(
        equalToConstant: max(3, 212 * CGFloat(item.count) / CGFloat(profile.sample))
      ).isActive = true
      let track = NSStackView(views: [bar, NSView()])
      track.spacing = 0
      track.widthAnchor.constraint(equalToConstant: 212).isActive = true
      breakdown.addArrangedSubview(row)
      breakdown.addArrangedSubview(track)
    }
  }
}
