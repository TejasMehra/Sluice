import AppKit

// Allocate the same thickness on both ends. A band represents an exact group
// of matched keys and uses the same selection action as its text equivalent.
final class FlowMap: NSView {
  var hitRegions = [(NSBezierPath, Int)]()
  var choose: ((Int) -> Void)?
  var entries = [(Transition, Int)]()
  var selected: Transition?
  override var isFlipped: Bool { true }
  override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
  override func mouseDown(with event: NSEvent) {
    let point = convert(event.locationInWindow, from: nil)
    if let hit = hitRegions.last(where: { $0.0.contains(point) }) { choose?(hit.1) }
  }
  override func draw(_ dirtyRect: NSRect) {
    hitRegions.removeAll()
    guard !entries.isEmpty else { return }
    let total = CGFloat(entries.reduce(0) { $0 + $1.1 })
    let indices = Array(entries.indices)
    let gap: CGFloat = 5
    let scale = (bounds.height - 12 - gap * CGFloat(entries.count - 1)) / total
    func slots(_ from: Bool) -> [CGFloat] {
      var offsets = Array(repeating: CGFloat(0), count: entries.count)
      var groups = [Data?]()
      var y: CGFloat = 6
      for (t, _) in entries {
        let key = from ? t.from : t.to
        if !groups.contains(key) { groups.append(key) }
      }
      let start = gap * CGFloat(entries.count - groups.count) / 2
      y += start
      for key in groups {
        for i in indices where (from ? entries[i].0.from : entries[i].0.to) == key {
          offsets[i] = y
          y += scale * CGFloat(entries[i].1)
        }
        y += gap
      }
      return offsets
    }
    let left = slots(true)
    let right = slots(false)
    for i in indices {
      let (t, n) = entries[i]
      let a = left[i]
      let b = right[i]
      let h = CGFloat(n) * scale
      let w = bounds.width
      let path = NSBezierPath()
      path.move(to: NSPoint(x: 3, y: a))
      path.curve(
        to: NSPoint(x: w - 3, y: b), controlPoint1: NSPoint(x: w * 0.55, y: a),
        controlPoint2: NSPoint(x: w * 0.45, y: b))
      path.line(to: NSPoint(x: w - 3, y: b + h))
      path.curve(
        to: NSPoint(x: 3, y: a + h), controlPoint1: NSPoint(x: w * 0.45, y: b + h),
        controlPoint2: NSPoint(x: w * 0.55, y: a + h))
      path.close()
      let color =
        t.from != t.to ? pine : [violet, NSColor.systemOrange, brick, brick, NSColor.darkGray][i]
      color.withAlphaComponent(
        selected == nil ? (t.from == t.to ? 0.24 : 0.76) : selected == t ? 0.9 : 0.09
      ).setFill()
      path.fill()
      color.setFill()
      NSRect(x: 0, y: a, width: 3, height: h).fill()
      NSRect(x: w - 3, y: b, width: 3, height: h).fill()
      hitRegions.append((path, i))
    }
  }
}
