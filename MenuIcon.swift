import AppKit

enum MenuIcon {
  static func image(dual: Bool, title: String) -> NSImage {
    let image = NSImage(size: NSSize(width: 20, height: 18), flipped: false) { _ in
      NSColor.black.set()
      func frame(_ rect: NSRect) {
        let outline = NSBezierPath(roundedRect: rect, xRadius: 2, yRadius: 2)
        outline.lineWidth = 1.5
        outline.stroke()
      }
      func bar(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) {
        NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h),
                     xRadius: 0.75, yRadius: 0.75).fill()
      }
      if dual {
        frame(NSRect(x: 1.25, y: 6.25, width: 14.5, height: 10))
        bar(7, 3, 3, 3)
        bar(4, 2, 9, 1.5)
        NSRect(x: 8, y: 1, width: 12, height: 11).fill(using: .clear)
        frame(NSRect(x: 10, y: 3.25, width: 8, height: 6.5))
        bar(8.5, 1.25, 11, 1.5)
      } else {
        frame(NSRect(x: 1.75, y: 4.75, width: 16.5, height: 11.5))
        bar(8.5, 1.75, 3, 3)
        bar(6, 1, 8, 1.5)
        let moon = NSBezierPath()
        moon.move(to: NSPoint(x: 10.5, y: 14.25))
        moon.curve(to: NSPoint(x: 6.5, y: 10.5), controlPoint1: NSPoint(x: 8.25, y: 14.25), controlPoint2: NSPoint(x: 6.5, y: 12.75))
        moon.curve(to: NSPoint(x: 13.75, y: 9.5), controlPoint1: NSPoint(x: 6.5, y: 6.25), controlPoint2: NSPoint(x: 12.5, y: 5.25))
        moon.curve(to: NSPoint(x: 10.5, y: 14.25), controlPoint1: NSPoint(x: 10.5, y: 8.5), controlPoint2: NSPoint(x: 8.5, y: 12))
        moon.close()
        moon.fill()
      }
      return true
    }
    image.isTemplate = true
    image.accessibilityDescription = title
    return image
  }
}
