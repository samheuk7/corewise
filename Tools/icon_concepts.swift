// Corewise 아이콘 콘셉트 6종 비교 이미지 생성 (시안 선택용)
import AppKit

let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let rad = CGFloat.pi / 180
func rgb(_ h: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a)
}
func mix(_ a: UInt32, _ b: UInt32, _ t: CGFloat) -> CGColor {
    func c(_ v: UInt32, _ s: UInt32) -> CGFloat { CGFloat(v >> s & 255) / 255 }
    return CGColor(srgbRed: c(a, 16) + (c(b, 16) - c(a, 16)) * t, green: c(a, 8) + (c(b, 8) - c(a, 8)) * t,
                   blue: c(a, 0) + (c(b, 0) - c(a, 0)) * t, alpha: 1)
}
func grad(_ cols: [UInt32]) -> CGGradient {
    CGGradient(colorsSpace: cs, colors: cols.map { rgb($0) } as CFArray,
               locations: cols.indices.map { CGFloat($0) / CGFloat(max(1, cols.count - 1)) })!
}
func fillLinear(_ ctx: CGContext, _ path: CGPath, _ cols: [UInt32], _ p0: CGPoint, _ p1: CGPoint) {
    ctx.saveGState(); ctx.addPath(path); ctx.clip()
    ctx.drawLinearGradient(grad(cols), start: p0, end: p1, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    ctx.restoreGState()
}
/// 색이 이어지는 두꺼운 호
func arc(_ ctx: CGContext, r: CGFloat, _ a0: CGFloat, _ a1: CGFloat, w: CGFloat, _ cols: [UInt32], cap: Bool = true) {
    let n = 140
    ctx.setLineWidth(w); ctx.setLineCap(.butt)
    for i in 0..<n {
        let t0 = CGFloat(i) / CGFloat(n), t1 = CGFloat(i + 1) / CGFloat(n)
        let seg = t0 * CGFloat(cols.count - 1), idx = min(Int(seg), cols.count - 2)
        ctx.setStrokeColor(mix(cols[idx], cols[idx + 1], seg - CGFloat(idx)))
        ctx.addArc(center: .zero, radius: r, startAngle: (a0 + (a1 - a0) * t0) * rad, endAngle: (a0 + (a1 - a0) * t1 + 0.5) * rad, clockwise: false)
        ctx.strokePath()
    }
    if cap {
        for (a, c) in [(a0, cols.first!), (a1, cols.last!)] {
            ctx.setFillColor(rgb(c))
            ctx.fillEllipse(in: CGRect(x: r * cos(a * rad) - w / 2, y: r * sin(a * rad) - w / 2, width: w, height: w))
        }
    }
}
func circle(_ ctx: CGContext, _ c: CGPoint, _ r: CGFloat, _ col: CGColor) {
    ctx.setFillColor(col); ctx.fillEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
}
func glow(_ ctx: CGContext, _ blur: CGFloat, _ col: CGColor, _ draw: () -> Void) {
    ctx.saveGState(); ctx.setShadow(offset: .zero, blur: blur, color: col); draw(); ctx.restoreGState()
}

/// 공통 배경(macOS 아이콘 그리드) 후 160단위 중심 좌표계로 전환
func canvas(_ px: Int, bg: [UInt32], _ body: (CGContext) -> Void) -> CGImage {
    let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let k = CGFloat(px) / 1024
    ctx.translateBy(x: 0, y: CGFloat(px)); ctx.scaleBy(x: k, y: -k)
    ctx.setLineJoin(.round)
    let rect = CGRect(x: 100, y: 100, width: 824, height: 824)
    let p = CGPath(roundedRect: rect, cornerWidth: 185, cornerHeight: 185, transform: nil)
    glow(ctx, 30, rgb(0, 0.3)) { ctx.addPath(p); ctx.setFillColor(rgb(bg.last!)); ctx.fillPath() }
    fillLinear(ctx, p, bg, CGPoint(x: 200, y: 100), CGPoint(x: 824, y: 924))
    ctx.saveGState(); ctx.addPath(p); ctx.clip()
    ctx.translateBy(x: 512, y: 512); ctx.scaleBy(x: 824 / 160, y: 824 / 160)
    body(ctx)
    ctx.restoreGState()
    return ctx.makeImage()!
}

// A. 모노그램 C — 게이지가 곧 C, 가운데 빛나는 코어
func conceptA(_ px: Int) -> CGImage {
    canvas(px, bg: [0x0F1C2E, 0x0A1020]) { ctx in
        arc(ctx, r: 44, 50, 310, w: 22, [0x00E0C6, 0x2F8CFF, 0x8A5CFF])
        glow(ctx, 14, rgb(0x5EF2DC, 0.9)) { circle(ctx, .zero, 11, rgb(0xE8FFFB)) }
        circle(ctx, CGPoint(x: 44 * cos(310 * rad), y: 44 * sin(310 * rad)), 5, rgb(0xFFFFFF))
    }
}

// B. 코어 링 — 빛나는 코어를 감싼 세 개의 사용량 호
func conceptB(_ px: Int) -> CGImage {
    canvas(px, bg: [0x15112B, 0x07060F]) { ctx in
        for (r, end, cols) in [(56, 330, [0x8A5CFF, 0xD16BFF]), (42, 250, [0x2F8CFF, 0x37D5FF]), (28, 290, [0x00D6A3, 0x9BF26B])] as [(CGFloat, CGFloat, [UInt32])] {
            ctx.setLineWidth(9); ctx.setLineCap(.round)
            ctx.addArc(center: .zero, radius: r, startAngle: 0, endAngle: 2 * .pi, clockwise: false)
            ctx.setStrokeColor(rgb(0xFFFFFF, 0.07)); ctx.strokePath()
            ctx.saveGState(); ctx.rotate(by: -90 * rad)
            arc(ctx, r: r, 0, end, w: 9, cols)
            ctx.restoreGState()
        }
        glow(ctx, 12, rgb(0xFFFFFF, 0.9)) { circle(ctx, .zero, 9, rgb(0xFFFFFF)) }
    }
}

// C. 지혜로운 올빼미 — 두 눈이 게이지
func conceptC(_ px: Int) -> CGImage {
    canvas(px, bg: [0xFFC36B, 0xFF7A59]) { ctx in
        // 머리
        let head = CGMutablePath()
        head.move(to: CGPoint(x: -52, y: -30)); head.addLine(to: CGPoint(x: -44, y: -58)); head.addLine(to: CGPoint(x: -26, y: -42))
        head.addQuadCurve(to: CGPoint(x: 26, y: -42), control: CGPoint(x: 0, y: -50))
        head.addLine(to: CGPoint(x: 44, y: -58)); head.addLine(to: CGPoint(x: 52, y: -30))
        head.addCurve(to: CGPoint(x: 0, y: 62), control1: CGPoint(x: 62, y: 20), control2: CGPoint(x: 34, y: 58))
        head.addCurve(to: CGPoint(x: -52, y: -30), control1: CGPoint(x: -34, y: 58), control2: CGPoint(x: -62, y: 20))
        head.closeSubpath()
        glow(ctx, 10, rgb(0x7A2E10, 0.35)) { ctx.addPath(head); ctx.setFillColor(rgb(0x2B2F4A)); ctx.fillPath() }
        fillLinear(ctx, head, [0x353A5C, 0x1E2138], CGPoint(x: 0, y: -60), CGPoint(x: 0, y: 60))
        for (x, v) in [(-22, 0.55), (22, 0.8)] as [(CGFloat, CGFloat)] {
            ctx.saveGState(); ctx.translateBy(x: x, y: -6)
            circle(ctx, .zero, 19, rgb(0xFFF6E8))
            arc(ctx, r: 15, 140, 140 + 260 * v, w: 4.5, [0x00C9A7, 0xFFB020, 0xFF5A4E])
            circle(ctx, .zero, 7, rgb(0x1E2138))
            circle(ctx, CGPoint(x: 2.5, y: -2.5), 2.2, rgb(0xFFFFFF))
            ctx.restoreGState()
        }
        let beak = CGMutablePath()
        beak.move(to: CGPoint(x: -6, y: 18)); beak.addLine(to: CGPoint(x: 6, y: 18)); beak.addLine(to: CGPoint(x: 0, y: 30)); beak.closeSubpath()
        ctx.addPath(beak); ctx.setFillColor(rgb(0xFFB020)); ctx.fillPath()
    }
}

// D. 코어 큐브 — 육각형 안의 입체 큐브
func conceptD(_ px: Int) -> CGImage {
    canvas(px, bg: [0x243B6B, 0x0D1530]) { ctx in
        func hex(_ r: CGFloat) -> CGPath {
            let p = CGMutablePath()
            for i in 0..<6 { let a = (CGFloat(i) * 60 - 90) * rad; let pt = CGPoint(x: r * cos(a), y: r * sin(a)); i == 0 ? p.move(to: pt) : p.addLine(to: pt) }
            p.closeSubpath(); return p
        }
        ctx.addPath(hex(58)); ctx.setLineWidth(6); ctx.setStrokeColor(rgb(0x5EC8FF, 0.35)); ctx.strokePath()
        let r: CGFloat = 36
        func pt(_ deg: CGFloat, _ rr: CGFloat = r) -> CGPoint { CGPoint(x: rr * cos(deg * rad), y: rr * sin(deg * rad)) }
        let top = CGMutablePath(); top.addLines(between: [pt(-90), pt(-30), .zero, pt(-150)]); top.closeSubpath()
        let left = CGMutablePath(); left.addLines(between: [pt(-150), .zero, pt(90), pt(150)]); left.closeSubpath()
        let right = CGMutablePath(); right.addLines(between: [pt(-30), pt(30), pt(90), .zero]); right.closeSubpath()
        glow(ctx, 18, rgb(0x37D5FF, 0.7)) { ctx.addPath(hex(36)); ctx.setFillColor(rgb(0x1B6FFF)); ctx.fillPath() }
        fillLinear(ctx, top, [0x9DF3FF, 0x37D5FF], pt(-90), .zero)
        fillLinear(ctx, left, [0x2F8CFF, 0x1B4FD8], pt(-150), pt(90))
        fillLinear(ctx, right, [0x1E5BFF, 0x5B2EE0], pt(-30), pt(90))
        ctx.setStrokeColor(rgb(0xFFFFFF, 0.5)); ctx.setLineWidth(1.2)
        ctx.move(to: .zero); ctx.addLine(to: pt(90)); ctx.move(to: .zero); ctx.addLine(to: pt(-30)); ctx.move(to: .zero); ctx.addLine(to: pt(-150)); ctx.strokePath()
    }
}

// E. 소용돌이 팬 — 냉각과 흐름
func conceptE(_ px: Int) -> CGImage {
    canvas(px, bg: [0xF7F9FC, 0xD5DEEC]) { ctx in
        arc(ctx, r: 58, 0, 359.5, w: 5, [0x37D5FF, 0x2F6BFF, 0x8A5CFF, 0x37D5FF], cap: false)
        let blade = CGMutablePath()
        blade.move(to: CGPoint(x: 0, y: -8))
        blade.addCurve(to: CGPoint(x: 44, y: -24), control1: CGPoint(x: 6, y: -40), control2: CGPoint(x: 36, y: -48))
        blade.addCurve(to: CGPoint(x: 6, y: 2), control1: CGPoint(x: 34, y: -12), control2: CGPoint(x: 18, y: -4))
        blade.closeSubpath()
        let cols: [[UInt32]] = [[0x37D5FF, 0x2F6BFF], [0x2F6BFF, 0x7B4DFF], [0x7B4DFF, 0x37D5FF]]
        for i in 0..<3 {
            ctx.saveGState(); ctx.rotate(by: CGFloat(i) * 120 * rad)
            glow(ctx, 6, rgb(0x2F3B66, 0.25)) { ctx.addPath(blade); ctx.setFillColor(rgb(cols[i][0])); ctx.fillPath() }
            fillLinear(ctx, blade, cols[i], CGPoint(x: 0, y: -40), CGPoint(x: 40, y: 0))
            ctx.restoreGState()
        }
        circle(ctx, .zero, 11, rgb(0xFFFFFF))
        circle(ctx, .zero, 5, rgb(0x2F3B66))
    }
}

// F. 파워 칩 — 성능·배터리를 상징하는 번개
func conceptF(_ px: Int) -> CGImage {
    canvas(px, bg: [0x2BE0A0, 0x0E8F7E]) { ctx in
        ctx.setStrokeColor(rgb(0xFFFFFF, 0.9)); ctx.setLineWidth(6); ctx.setLineCap(.round)
        for o: CGFloat in [-18, 0, 18] {
            for (x0, y0, x1, y1) in [(o, -40, o, -52), (o, 40, o, 52), (-40, o, -52, o), (40, o, 52, o)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
                ctx.move(to: CGPoint(x: x0, y: y0)); ctx.addLine(to: CGPoint(x: x1, y: y1))
            }
        }
        ctx.strokePath()
        let chip = CGPath(roundedRect: CGRect(x: -40, y: -40, width: 80, height: 80), cornerWidth: 16, cornerHeight: 16, transform: nil)
        glow(ctx, 10, rgb(0x064D44, 0.4)) { ctx.addPath(chip); ctx.setFillColor(rgb(0xFFFFFF)); ctx.fillPath() }
        let bolt = CGMutablePath()
        bolt.addLines(between: [CGPoint(x: 6, y: -30), CGPoint(x: -16, y: 4), CGPoint(x: -1, y: 4), CGPoint(x: -6, y: 30),
                                CGPoint(x: 16, y: -4), CGPoint(x: 1, y: -4)])
        bolt.closeSubpath()
        fillLinear(ctx, bolt, [0x18C99A, 0x0B7F86], CGPoint(x: 0, y: -30), CGPoint(x: 0, y: 30))
    }
}

func png(_ img: CGImage) -> Data { NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])! }

let concepts: [(Int) -> CGImage] = [conceptA, conceptB, conceptC, conceptD, conceptE, conceptF]
let args = CommandLine.arguments
if args.count > 2, args[1] == "--export", let n = Int(args[2]), (1...6).contains(n) {
    // 선택한 시안을 iconset으로 내보내기: --export <번호> <iconset 폴더>
    let f = concepts[n - 1], dir = URL(fileURLWithPath: args[3])
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    for b in [16, 32, 128, 256, 512] {
        try! png(f(b)).write(to: dir.appendingPathComponent("icon_\(b)x\(b).png"))
        try! png(f(b * 2)).write(to: dir.appendingPathComponent("icon_\(b)x\(b)@2x.png"))
    }
    try! png(f(1024)).write(to: dir.appendingPathComponent("../AppIcon-1024.png"))
    exit(0)
}
// 비교 시트: 3 x 2
let size = 400, gap = 28
let W = size * 3 + gap * 4, H = size * 2 + gap * 3
let sheet = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
sheet.setFillColor(rgb(0xEEF0F4)); sheet.fill(CGRect(x: 0, y: 0, width: W, height: H))
for (i, f) in concepts.enumerated() {
    let col = i % 3, row = 1 - i / 3
    sheet.draw(f(size), in: CGRect(x: gap + col * (size + gap), y: gap + row * (size + gap), width: size, height: size))
}
try! png(sheet.makeImage()!).write(to: URL(fileURLWithPath: args.count > 1 ? args[1] : "concepts.png"))
