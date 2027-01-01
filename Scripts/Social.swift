// Builds the share pictures from a real screenshot: Site/share.png (GitHub) and Site/og.png (web).
import AppKit

func picture(_ path: String, _ width: Int, _ height: Int, _ content: () -> Void) throws {
  let data = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
    bytesPerRow: 0, bitsPerPixel: 0)!
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: data)
  content()
  NSGraphicsContext.restoreGraphicsState()
  try data.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}
func background() {
  func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor {
    NSColor(srgbRed: r, green: g, blue: b, alpha: 1)
  }
  NSGradient(colors: [color(0.89, 0.97, 1), color(0.73, 0.94, 0.95), color(0.43, 0.79, 1)])!
    .draw(in: NSRect(x: 0, y: 0, width: 1280, height: 680), angle: 345)
  NSColor.white.withAlphaComponent(0.32).setStroke()
  for i in 0..<15 {
    let r = 350.0 + CGFloat(i) * 21
    NSBezierPath(ovalIn: NSRect(x: 1000 - r, y: 200 - r, width: r * 2, height: r * 2)).stroke()
  }
}
func words() {
  func line(_ text: String, _ y: CGFloat, _ size: CGFloat, _ weight: NSFont.Weight) {
    (text as NSString).draw(
      at: NSPoint(x: 2, y: y),
      withAttributes: [
        .font: NSFont.systemFont(ofSize: size, weight: weight),
        .foregroundColor: NSColor(srgbRed: 0.02, green: 0.13, blue: 0.22, alpha: 1),
      ])
  }
  line("Miknasa", 227, 90, .bold)
  line("See what takes up space.", 156, 34, .medium)
  line("Choose what goes.", 111, 34, .medium)
  line("FOR MAC    /    ENGLISH + ARABIC", 20, 17, .semibold)
}
let shot = NSImage(contentsOfFile: "Site/en-results.png")!
let icon = NSImage(contentsOfFile: "Site/icon.png")!
func window() {
  let rect = NSRect(x: 34, y: 50, width: 690, height: 690 * shot.size.height / shot.size.width)
  let path = NSBezierPath(roundedRect: rect, xRadius: 16, yRadius: 16)
  NSGraphicsContext.saveGraphicsState()
  let shadow = NSShadow()
  shadow.shadowColor = NSColor.black.withAlphaComponent(0.32)
  shadow.shadowBlurRadius = 30
  shadow.shadowOffset = NSSize(width: 0, height: -12)
  shadow.set()
  NSColor.white.setFill()
  path.fill()
  NSGraphicsContext.restoreGraphicsState()
  NSGraphicsContext.saveGraphicsState()
  path.addClip()
  shot.draw(in: rect)
  NSGraphicsContext.restoreGraphicsState()
}
func move(_ x: CGFloat, _ y: CGFloat, _ content: () -> Void) {
  NSGraphicsContext.saveGraphicsState()
  let t = NSAffineTransform()
  t.translateX(by: x, yBy: y)
  t.concat()
  content()
  NSGraphicsContext.restoreGraphicsState()
}
func whole() {
  icon.draw(in: NSRect(x: 52, y: 412, width: 136, height: 136))
  move(62, 62, words)
  move(510, 30, window)
}
// Parts placed in Miknasa.idml.
try picture("Design/Canvas.png", 1280, 640, background)
try picture("Design/Wordmark.png", 480, 380, words)
try picture("Design/Window.png", 760, 560, window)
try picture("Site/share.png", 1280, 640) {
  background()
  whole()
}
try picture("Site/og.png", 1200, 630) {
  let t = NSAffineTransform()
  t.scale(by: 0.9375)
  t.concat()
  background()
  move(0, 16, whole)
}
