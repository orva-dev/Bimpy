import AppKit
import SwiftUI

/// A mouse-only tooltip that can extend across the sidebar divider without clipping.
struct QuotaHover: NSViewRepresentable {
  let text: String

  func makeNSView(context: Context) -> Anchor {
    let view = Anchor()
    view.text = text
    return view
  }

  func updateNSView(_ view: Anchor, context: Context) {
    guard view.text != text else { return }
    view.text = text
    if view.isShowing { view.show() }
  }

  static func dismantleNSView(_ view: Anchor, coordinator: ()) { view.hide() }

  final class Anchor: NSView {
    var text = ""
    private var tracking: NSTrackingArea?
    private var panel: NSPanel?
    var isShowing: Bool { panel != nil }

    // The overlay never intercepts clicks or focus.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func updateTrackingAreas() {
      super.updateTrackingAreas()
      if let tracking { removeTrackingArea(tracking) }
      let area = NSTrackingArea(
        rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
        owner: self, userInfo: nil)
      addTrackingArea(area)
      tracking = area
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
      NotificationCenter.default.removeObserver(self)
      hide()
      super.viewWillMove(toWindow: newWindow)
      if let newWindow {
        NotificationCenter.default.addObserver(
          self, selector: #selector(windowResigned), name: NSWindow.didResignKeyNotification,
          object: newWindow)
      }
    }

    override func mouseEntered(with event: NSEvent) { show() }
    override func mouseExited(with event: NSEvent) { hide() }
    @objc private func windowResigned() { hide() }

    func hide() {
      guard let panel else { return }
      panel.parent?.removeChildWindow(panel)
      panel.orderOut(nil)
      self.panel = nil
    }

    func show() {
      guard let parent = window, parent.isKeyWindow, !text.isEmpty,
        let screen = parent.screen else { hide(); return }
      hide()

      let font = NSFont.systemFont(ofSize: 13)
      let lines = text.components(separatedBy: "\n")
      let margin: CGFloat = 14
      let lineHeight: CGFloat = 18
      let vertical: CGFloat = 6
      let visible = screen.visibleFrame.insetBy(dx: 6, dy: 6)
      let maxTextWidth = max(80, visible.width - margin * 2)
      let sizes = lines.map {
        (String($0) as NSString).boundingRect(
          with: NSSize(width: maxTextWidth, height: .greatestFiniteMagnitude),
          options: [.usesLineFragmentOrigin, .usesFontLeading],
          attributes: [.font: font])
      }
      let width = min(visible.width, ceil(sizes.map(\.width).max() ?? 0) + margin * 2)
      let heights = sizes.map { max(lineHeight, ceil($0.height)) }
      let height = heights.reduce(vertical * 2, +)
      let content = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
      content.wantsLayer = true
      content.layer?.backgroundColor = NSColor(srgbRed: 0.10, green: 0.10, blue: 0.11, alpha: 1).cgColor
      content.layer?.cornerRadius = 14
      var y = height - vertical
      for (index, line) in lines.enumerated() {
        y -= heights[index]
        let label = NSTextField(wrappingLabelWithString: line)
        label.font = font
        label.textColor = .white
        label.alignment = .left
        label.frame = NSRect(x: margin, y: y, width: width - margin * 2, height: heights[index])
        content.addSubview(label)
      }

      let anchor = parent.convertToScreen(convert(bounds, to: nil))
      let x = min(max(anchor.midX - width / 2, visible.minX), visible.maxX - width)
      let above = anchor.maxY + 6
      let yPosition = above + height <= visible.maxY ? above : max(visible.minY, anchor.minY - height - 6)
      let frame = NSRect(x: x, y: yPosition, width: width, height: height)
      let pop = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
        backing: .buffered, defer: false)
      pop.isOpaque = false
      pop.backgroundColor = .clear
      pop.hasShadow = true
      pop.ignoresMouseEvents = true
      pop.hidesOnDeactivate = true
      pop.isReleasedWhenClosed = false
      pop.contentView = content
      parent.addChildWindow(pop, ordered: .above)
      pop.orderFront(nil)
      panel = pop
    }
  }
}
