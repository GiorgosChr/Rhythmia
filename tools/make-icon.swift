// Renders the Rhythmia icon: a violet neon tesseract whose inner cell is a square pyramid.
// Usage: swift make-icon.swift <out.png> <ios|mac> <background hex, e.g. 1E1E1E>
import AppKit
import CoreGraphics
import Foundation

let args = CommandLine.arguments
let outPath = args[1]
let mac = args.count > 2 && args[2] == "mac"
let S: CGFloat = 1024
let hex = UInt32(args.count > 3 ? args[3] : "1E1E1E", radix: 16)!
let bg = (r: Double((hex >> 16) & 0xFF) / 255, g: Double((hex >> 8) & 0xFF) / 255, b: Double(hex & 0xFF) / 255)
let lightBackground = (bg.r + bg.g + bg.b) / 3 > 0.5

typealias V3 = (x: Double, y: Double, z: Double)

func rot3(_ p: V3, yaw: Double, pitch: Double) -> V3 {
    let x1 = p.x * cos(yaw) + p.z * sin(yaw), z1 = -p.x * sin(yaw) + p.z * cos(yaw)
    let y2 = p.y * cos(pitch) - z1 * sin(pitch), z2 = p.y * sin(pitch) + z1 * cos(pitch)
    return (x1, y2, z2)
}

// A tesseract whose inner cell is a square pyramid: an outer cube, the pyramid inside it, and
// connectors from the cube's bottom corners to the pyramid's base and its top corners to the apex.
let cube: [V3] = (0..<8).map { i in (i & 1 == 0 ? -1.0 : 1.0, i & 2 == 0 ? -1.0 : 1.0, i & 4 == 0 ? -1.0 : 1.0) }
var cubeEdges: [(Int, Int)] = []
for i in 0..<8 { for d in 0..<3 where (i >> d) & 1 == 0 { cubeEdges.append((i, i | (1 << d))) } }
let base = 0.42, apexY = 0.46, baseY = -0.46
// Base corners listed in the same x/z order as the cube's bottom corners (0, 1, 4, 5).
let pyr: [V3] = [(-base, baseY, -base), (base, baseY, -base), (-base, baseY, base), (base, baseY, base), (0, apexY, 0)]
let pEdges = [(0, 1), (1, 3), (3, 2), (2, 0), (0, 4), (1, 4), (2, 4), (3, 4)]
let connectors: [(Int, Int)] = [(0, 0), (1, 1), (4, 2), (5, 3), (2, 4), (3, 4), (6, 4), (7, 4)]  // (cube, pyramid)

let yaw = 0.42, pitch = -0.28, camera = 6.0
func rotated(_ p: V3) -> (x: Double, y: Double, z: Double) {
    let r = rot3(p, yaw: yaw, pitch: pitch)
    let k = camera / (camera + r.z)  // pinhole perspective, camera on -z
    return (r.x * k, r.y * k, r.z)
}
// Fit the tesseract's projected bounding box into the tile.
let raw = cube.map { rotated($0) }
let minX = raw.map(\.x).min()!, maxX = raw.map(\.x).max()!, minY = raw.map(\.y).min()!, maxY = raw.map(\.y).max()!
let target = (mac ? 824.0 : 1024.0) * 0.70
let scale = target / max(maxX - minX, maxY - minY)
let mid = (x: (minX + maxX) / 2, y: (minY + maxY) / 2)
func screen(_ p: V3) -> (CGPoint, Double) {
    let r = rotated(p)
    return (CGPoint(x: Double(S) / 2 + (r.x - mid.x) * scale, y: Double(S) / 2 + (r.y - mid.y) * scale), r.z)
}

let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

// Background: gray gradient. iOS gets a full-bleed square; macOS a rounded tile with margin.
let tile = mac ? CGRect(x: 100, y: 100, width: 824, height: 824) : CGRect(x: 0, y: 0, width: S, height: S)
let tilePath = mac ? CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil) : CGPath(rect: tile, transform: nil)
if mac {
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: CGColor(gray: 0, alpha: 0.45))
    ctx.addPath(tilePath); ctx.setFillColor(CGColor(srgbRed: bg.r, green: bg.g, blue: bg.b, alpha: 1)); ctx.fillPath()
    ctx.restoreGState()
}
ctx.saveGState()
ctx.addPath(tilePath); ctx.clip()
ctx.setFillColor(CGColor(srgbRed: bg.r, green: bg.g, blue: bg.b, alpha: 1)); ctx.fill(tile)  // the app's background color

let violet = (r: 0.72, g: 0.25, b: 1.0)
func color(_ c: (r: Double, g: Double, b: Double), _ alpha: Double) -> CGColor { CGColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: alpha) }

func neonLine(_ p: CGPoint, _ q: CGPoint, _ c: (r: Double, g: Double, b: Double), width: CGFloat, alpha: Double) {
    // Glow reads on dark; on light it only blurs, so keep it tight there.
    let passes: [(CGFloat, Double, Double)] = lightBackground ? [(width * 1.6, 8, 0.25), (width, 3, 1)] : [(width * 2.2, 28, 0.35), (width, 12, 0.9)]
    for (w, blur, al) in passes {
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: CGFloat(blur), color: color(c, alpha))
        ctx.setStrokeColor(color(c, alpha * al)); ctx.setLineWidth(w); ctx.setLineCap(.round)
        ctx.move(to: p); ctx.addLine(to: q); ctx.strokePath()
        ctx.restoreGState()
    }
    // white-hot core (dark backgrounds only)
    guard !lightBackground else { return }
    ctx.setStrokeColor(CGColor(gray: 1, alpha: alpha * 0.55)); ctx.setLineWidth(width * 0.35); ctx.setLineCap(.round)
    ctx.move(to: p); ctx.addLine(to: q); ctx.strokePath()
}

// Everything in violet; depth sets brightness and width so the 3D reads in one color.
let c3 = cube.map { screen($0) }, p3 = pyr.map { screen($0) }
let allZ = (c3 + p3).map(\.1), zMin = allZ.min()!, zMax = allZ.max()!
func depth(_ z1: Double, _ z2: Double) -> Double { ((z1 + z2) / 2 - zMin) / (zMax - zMin) }  // 0 near … 1 far
var lines: [(CGPoint, CGPoint, Double, CGFloat)] = []  // from, to, depth, width
let w: CGFloat = mac ? 1 : 1.15
for (i, j) in cubeEdges { lines.append((c3[i].0, c3[j].0, depth(c3[i].1, c3[j].1), 10 * w)) }
for (i, j) in connectors { lines.append((c3[i].0, p3[j].0, depth(c3[i].1, p3[j].1), 6 * w)) }
for (i, j) in pEdges { lines.append((p3[i].0, p3[j].0, depth(p3[i].1, p3[j].1), 13 * w)) }
func sub(_ a: V3, _ b: V3) -> V3 { (a.x - b.x, a.y - b.y, a.z - b.z) }
func cross(_ a: V3, _ b: V3) -> V3 { (a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x) }
func norm(_ a: V3) -> V3 { let l = (a.x * a.x + a.y * a.y + a.z * a.z).squareRoot(); return (a.x / l, a.y / l, a.z / l) }
let light = norm((-0.5, 1.0, -0.7))
for f in [[0, 1, 4], [1, 3, 4], [3, 2, 4], [2, 0, 4], [0, 2, 3, 1]] {
    let v = f.map { rot3(pyr[$0], yaw: yaw, pitch: pitch) }
    var n = norm(cross(sub(v[1], v[0]), sub(v[2], v[0])))
    let centre = v.reduce((0.0, 0.0, 0.0)) { ($0.0 + $1.x, $0.1 + $1.y, $0.2 + $1.z) }
    if n.x * centre.0 + n.y * centre.1 + n.z * centre.2 < 0 { n = (-n.x, -n.y, -n.z) }  // outward
    let lightL = rot3(light, yaw: 0, pitch: 0)
    let lit = max(0, n.x * lightL.x + n.y * lightL.y + n.z * lightL.z)
    let facing = n.z < 0  // toward the camera
    ctx.beginPath(); ctx.move(to: p3[f[0]].0); for k in f.dropFirst() { ctx.addLine(to: p3[k].0) }; ctx.closePath()
    ctx.setFillColor(color(violet, facing ? 0.06 + 0.22 * lit : 0.04)); ctx.fillPath()
}
for (p, q, d, width) in lines.sorted(by: { $0.2 > $1.2 }) {
    neonLine(p, q, violet, width: width * (1 - 0.45 * d), alpha: 1 - 0.7 * d)
}

ctx.restoreGState()

let image = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: outPath))
print("wrote", outPath)
