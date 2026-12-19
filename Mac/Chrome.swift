import AppKit

let ink = NSColor(srgbRed: 0.15, green: 0.16, blue: 0.18, alpha: 1)
let paper = NSColor(srgbRed: 0.985, green: 0.983, blue: 0.972, alpha: 1)
let rule = NSColor(srgbRed: 0.88, green: 0.88, blue: 0.86, alpha: 1)
let pine = NSColor(srgbRed: 0.045, green: 0.43, blue: 0.30, alpha: 1)
let brick = NSColor(srgbRed: 0.72, green: 0.19, blue: 0.13, alpha: 1)
let violet = NSColor(srgbRed: 0.37, green: 0.28, blue: 0.67, alpha: 1)

final class GridRow: NSTableRowView {
  override func drawSelection(in dirtyRect: NSRect) {
    NSColor(srgbRed: 1, green: 0.938, blue: 0.856, alpha: 1).setFill()
    bounds.fill()
    flame.setFill()
    NSRect(x: 0, y: 0, width: 3, height: bounds.height).fill()
  }
  override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }
}
extension Workspace {
  func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { GridRow() }
}

final class Heading: NSTableHeaderCell {
  override func draw(withFrame frame: NSRect, in view: NSView) {
    paper.setFill()
    frame.fill()
    rule.setFill()
    NSRect(x: frame.maxX - 1, y: frame.minY + 5, width: 1, height: frame.height - 10).fill()
    NSRect(x: frame.minX, y: frame.maxY - 1, width: frame.width, height: 1).fill()
    let style = NSMutableParagraphStyle()
    style.lineBreakMode = .byTruncatingTail
    (stringValue as NSString).draw(
      in: frame.insetBy(dx: 6, dy: 3),
      withAttributes: [
        .font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: ink,
        .paragraphStyle: style,
      ])
  }
}
