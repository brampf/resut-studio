import AppKit
// Draws the app icon: a closed eyelid in layered paper with a kohl line, lashes, drop
// and spiral after the Eye of Horus. From the repository root, run:
//   swift tools/app-icon.swift macOS/Studio/Assets.xcassets/AppIcon.appiconset
guard CommandLine.arguments.count == 2 else { fatalError("usage: swift tools/app-icon.swift <output directory>") }
let out = CommandLine.arguments[1]
let space = CGColorSpace(name: CGColorSpace.sRGB)!
func c(_ h: Int, _ a: CGFloat = 1) -> CGColor { CGColor(colorSpace: space, components: [CGFloat(h >> 16 & 255)/255, CGFloat(h >> 8 & 255)/255, CGFloat(h & 255)/255, a])! }
typealias Pair = (Int, Int)
struct Style { var lids: [Pair]; var lash: Pair; var eye: Pair; var lower: [Pair]; var edge: CGFloat = 0.35 }
// All coordinates: 1024 canvas, y up, tile 100...924.
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
struct Curve { var a: CGPoint, b: CGPoint, c: CGPoint, d: CGPoint
  init(_ side: CGFloat, _ mid: CGFloat) { // passes through (512, mid), ends at height side
    let k = (mid - 0.25*side)/0.75
    a = CGPoint(x: 40, y: side); b = CGPoint(x: 320, y: k); c = CGPoint(x: 704, y: k); d = CGPoint(x: 984, y: side) }
  func at(_ t: CGFloat) -> CGPoint { let u = 1-t; func f(_ p: CGFloat, _ q: CGFloat, _ r: CGFloat, _ s: CGFloat) -> CGFloat { u*u*u*p + 3*u*u*t*q + 3*u*t*t*r + t*t*t*s }
    return CGPoint(x: f(a.x,b.x,c.x,d.x), y: f(a.y,b.y,c.y,d.y)) }
  func sheet(up: Bool) -> CGPath { let p = CGMutablePath(), y: CGFloat = up ? 1400 : -400
    p.move(to: a); p.addCurve(to: d, control1: b, control2: c); p.addLine(to: CGPoint(x: 1400, y: d.y)); p.addLine(to: CGPoint(x: 1400, y: y)); p.addLine(to: CGPoint(x: -400, y: y)); p.addLine(to: CGPoint(x: -400, y: a.y)); p.closeSubpath(); return p }
}
func draw(_ s: Style, _ px: Int) -> CGImage {
  let g = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  let k = CGFloat(px)/1024; g.scaleBy(x: k, y: k)
  let small = px <= 64
  g.addPath(CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)); g.clip()
  func paper(_ path: CGPath, _ col: Pair, _ y1: CGFloat, _ y0: CGFloat, depth: CGFloat) {
    for (dy, blur, al) in [(0.35*depth, 0.5*depth, 0.35), (depth, 1.9*depth, 0.42)] as [(CGFloat, CGFloat, CGFloat)] {
      g.saveGState(); g.setShadow(offset: CGSize(width: 0, height: -dy*k), blur: blur*k, color: c(0x0A0820, al)); g.addPath(path); g.setFillColor(c(col.0)); g.fillPath(); g.restoreGState() }
    g.saveGState(); g.addPath(path); g.clip()
    g.drawLinearGradient(CGGradient(colorsSpace: space, colors: [c(col.0), c(col.1)] as CFArray, locations: [0, 1])!, start: CGPoint(x: 0, y: y1), end: CGPoint(x: 0, y: y0), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    if !small { g.addPath(path); g.setStrokeColor(c(0xFFFFFF, s.edge)); g.setLineWidth(5); g.strokePath() } // lit cut edge
    g.restoreGState()
  }
  // eye, then the lower lid sheets rising towards the viewer
  g.drawLinearGradient(CGGradient(colorsSpace: space, colors: [c(s.eye.0), c(s.eye.1)] as CFArray, locations: [0, 1])!, start: CGPoint(x: 0, y: 560), end: CGPoint(x: 0, y: 230), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
  for (i, col) in s.lower.enumerated() { let y = 236 - CGFloat(i)*62; paper(Curve(y + 190 - CGFloat(i)*16, y).sheet(up: false), col, y+200, y-80, depth: 13) }
  // lashes hang from the lash line and lie over the lower lid
  // dark kohl line along the lid, joined with the lashes into one sheet
  let line = Curve(600, 432), bold: CGFloat = small ? 1.35 : 1
  var sheet = Curve(600 - 40*bold, 432 - 34*bold).sheet(up: true)
  func add(_ p: CGPath) { sheet = sheet.union(p) }
  func stroke(_ p: CGPath, _ w: CGFloat) { add(p.copy(strokingWithWidth: w, lineCap: .round, lineJoin: .round, miterLimit: 4)) }
  // bar from the lash line: angle off vertical, width at the lid and at the end
  func bar(_ t: CGFloat, _ ang: CGFloat, _ len: CGFloat, _ w0: CGFloat, _ w1: CGFloat) {
    let p = line.at(t), d = CGPoint(x: sin(ang), y: -cos(ang)), n = CGPoint(x: -d.y, y: d.x), q = CGMutablePath()
    func at(_ a: CGFloat, _ b: CGFloat) -> CGPoint { CGPoint(x: p.x + d.x*a + n.x*b, y: p.y + d.y*a + n.y*b) }
    q.move(to: at(0, w0)); q.addLine(to: at(len, w1))
    q.addLine(to: at(len, -w1)); q.addLine(to: at(0, -w0)); q.closeSubpath(); add(q)
  }
  // short flared lashes, then the drop and the spiral
  bar(0.225, -0.62, 128, 13*bold, 22*bold); bar(0.335, -0.36, 138, 13*bold, 22*bold)
  let drop = CGMutablePath(); drop.move(to: CGPoint(x: 428, y: 440)); drop.addLine(to: CGPoint(x: 520, y: 430))
  drop.addCurve(to: CGPoint(x: 470, y: 178), control1: CGPoint(x: 496, y: 350), control2: CGPoint(x: 482, y: 270))
  drop.addCurve(to: CGPoint(x: 428, y: 440), control1: CGPoint(x: 440, y: 260), control2: CGPoint(x: 438, y: 350)); drop.closeSubpath(); add(drop)
  let curl = CGMutablePath(); curl.move(to: CGPoint(x: 580, y: 430))
  curl.addCurve(to: CGPoint(x: 742, y: 206), control1: CGPoint(x: 606, y: 320), control2: CGPoint(x: 660, y: 216))
  curl.addCurve(to: CGPoint(x: 822, y: 290), control1: CGPoint(x: 800, y: 200), control2: CGPoint(x: 832, y: 240))
  curl.addCurve(to: CGPoint(x: 742, y: 312), control1: CGPoint(x: 812, y: 338), control2: CGPoint(x: 756, y: 346))
  curl.addCurve(to: CGPoint(x: 768, y: 276), control1: CGPoint(x: 734, y: 292), control2: CGPoint(x: 748, y: 274))
  stroke(curl, 34*bold)
  paper(sheet, s.lash, 480, 220, depth: 15)
  // closed upper lid: lowest sheet carries the lash line, the others step up to the crease
  for (i, col) in s.lids.enumerated() { let y = 432 + CGFloat(i)*150; paper(Curve(600 + CGFloat(i)*112, y).sheet(up: true), col, y+330, y, depth: 20) }
  return g.makeImage()!
}
let style = Style(lids: [(0x4B4AA6, 0x5E5BBE), (0x282A6E, 0x33357F)], lash: (0x1B1C4C, 0x1B1C4C), eye: (0xFFDFA6, 0xFBC98A), lower: [(0xF3A978, 0xF0A074), (0xE58672, 0xDD7A70)])
for size in [16, 32, 64, 128, 256, 512, 1024] {
  let image = NSBitmapImageRep(cgImage: draw(style, size))
  try! image.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/icon-\(size).png"))
}
