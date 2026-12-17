// Corewise 아이콘 — Apple Liquid Glass 스타일 시안 4종
// 사용: icon_glass <비교시트.png>   ·   icon_glass --export <번호> <iconset 폴더>
import AppKit
import CoreImage

let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let rad = CGFloat.pi / 180
func rgb(_ h: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a)
}
func grad(_ cols: [CGColor], _ locs: [CGFloat]? = nil) -> CGGradient {
    CGGradient(colorsSpace: cs, colors: cols as CFArray, locations: locs ?? cols.indices.map { CGFloat($0) / CGFloat(max(1, cols.count - 1)) })!
}

/// 연속 곡률(스쿼클) 경로 — Apple 아이콘 모서리
func squircle(_ r: CGRect, n: CGFloat = 5) -> CGPath {
    let p = CGMutablePath()
    let a = r.width / 2, b = r.height / 2, c = CGPoint(x: r.midX, y: r.midY)
    for i in 0...360 {
        let t = CGFloat(i) * rad
        let ct = cos(t), st = sin(t)
        let x = a * copysign(pow(abs(ct), 2 / n), ct), y = b * copysign(pow(abs(st), 2 / n), st)
        let pt = CGPoint(x: c.x + x, y: c.y + y)
        i == 0 ? p.move(to: pt) : p.addLine(to: pt)
    }
    p.closeSubpath()
    return p
}

func linearFill(_ ctx: CGContext, _ path: CGPath, _ g: CGGradient, _ p0: CGPoint, _ p1: CGPoint) {
    ctx.saveGState(); ctx.addPath(path); ctx.clip()
    ctx.drawLinearGradient(g, start: p0, end: p1, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    ctx.restoreGState()
}

/// 바깥쪽에만 생기는 부드러운 그림자
func outerShadow(_ ctx: CGContext, _ path: CGPath, blur: CGFloat, dy: CGFloat, alpha: CGFloat) {
    ctx.saveGState()
    let big = CGMutablePath(); big.addRect(CGRect(x: -2000, y: -2000, width: 4000, height: 4000)); big.addPath(path)
    ctx.addPath(big); ctx.clip(using: .evenOdd)
    ctx.setShadow(offset: CGSize(width: 0, height: dy), blur: blur, color: rgb(0x000000, alpha))
    ctx.addPath(path); ctx.setFillColor(rgb(0x000000)); ctx.fillPath()
    ctx.restoreGState()
}

/// Liquid Glass 재질: 반투명 본체 + 위쪽 반사광 + 밝은 테두리
func glass(_ ctx: CGContext, _ path: CGPath, tint: CGColor = rgb(0xFFFFFF, 0.22), shadow: Bool = true) {
    let box = path.boundingBox
    if shadow { outerShadow(ctx, path, blur: box.height * 0.18, dy: box.height * 0.06, alpha: 0.28) }
    ctx.addPath(path); ctx.setFillColor(tint); ctx.fillPath()
    linearFill(ctx, path, grad([rgb(0xFFFFFF, 0.55), rgb(0xFFFFFF, 0.08), rgb(0xFFFFFF, 0.0), rgb(0xFFFFFF, 0.12)], [0, 0.45, 0.7, 1]),
               CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.maxX * 0.4 + box.minX * 0.6, y: box.maxY))
    // 테두리: 위는 밝게, 아래는 은은하게
    ctx.saveGState(); ctx.addPath(path); ctx.setLineWidth(box.height * 0.022); ctx.replacePathWithStrokedPath(); ctx.clip()
    ctx.drawLinearGradient(grad([rgb(0xFFFFFF, 0.95), rgb(0xFFFFFF, 0.15), rgb(0xFFFFFF, 0.45)], [0, 0.6, 1]),
                           start: CGPoint(x: box.midX, y: box.minY), end: CGPoint(x: box.midX, y: box.maxY), options: [])
    ctx.restoreGState()
}

/// 흐린 색 번짐 (유리 뒤 빛)
func blurredBlob(_ ctx: CGContext, px: CGFloat, _ draw: (CGContext) -> Void, radius: CGFloat) {
    let size = Int(px)
    let off = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    off.concatenate(ctx.ctm)
    draw(off)
    let ci = CIImage(cgImage: off.makeImage()!)
    let blurred = ci.clampedToExtent().applyingGaussianBlur(sigma: Double(radius)).cropped(to: ci.extent)
    let img = CIContext().createCGImage(blurred, from: ci.extent)!
    ctx.saveGState()
    ctx.concatenate(ctx.ctm.inverted())
    ctx.draw(img, in: CGRect(x: 0, y: 0, width: size, height: size))
    ctx.restoreGState()
}

func thickArc(_ ctx: CGContext, r: CGFloat, _ a0: CGFloat, _ a1: CGFloat, w: CGFloat) -> CGPath {
    let p = CGMutablePath()
    p.addArc(center: .zero, radius: r, startAngle: a0 * rad, endAngle: a1 * rad, clockwise: false)
    return p.copy(strokingWithWidth: w, lineCap: .round, lineJoin: .round, miterLimit: 1)
}

/// 공통: 배경 스쿼클 + 위쪽 광택. 내부는 1024 기준 중심 좌표(±412)
func canvas(_ px: Int, bg: [UInt32], _ body: (CGContext, CGFloat) -> Void) -> CGImage {
    let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let k = CGFloat(px) / 1024
    ctx.translateBy(x: 0, y: CGFloat(px)); ctx.scaleBy(x: k, y: -k)
    ctx.setLineJoin(.round); ctx.setLineCap(.round)
    let rect = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = squircle(rect)
    outerShadow(ctx, shape, blur: 36, dy: 14, alpha: 0.3)
    linearFill(ctx, shape, grad(bg.map { rgb($0) }), CGPoint(x: 512, y: 100), CGPoint(x: 512, y: 924))
    ctx.saveGState(); ctx.addPath(shape); ctx.clip()
    // 위쪽 부드러운 광택
    ctx.drawRadialGradient(grad([rgb(0xFFFFFF, 0.28), rgb(0xFFFFFF, 0)]), startCenter: CGPoint(x: 512, y: 60), startRadius: 0,
                           endCenter: CGPoint(x: 512, y: 60), endRadius: 620, options: [])
    ctx.translateBy(x: 512, y: 512)
    body(ctx, CGFloat(px))
    ctx.restoreGState()
    // 가장자리 얇은 하이라이트
    ctx.saveGState(); ctx.addPath(shape); ctx.setLineWidth(6); ctx.replacePathWithStrokedPath(); ctx.clip()
    ctx.drawLinearGradient(grad([rgb(0xFFFFFF, 0.5), rgb(0xFFFFFF, 0.05), rgb(0xFFFFFF, 0.15)], [0, 0.5, 1]),
                           start: CGPoint(x: 512, y: 100), end: CGPoint(x: 512, y: 924), options: [])
    ctx.restoreGState()
    return ctx.makeImage()!
}

// 1. 글래스 게이지 — 반투명 유리 링 + 빛나는 진행 호
func g1(_ px: Int) -> CGImage {
    canvas(px, bg: [0x3D8BFF, 0x1E4FD8, 0x1B2E9E]) { ctx, px in
        blurredBlob(ctx, px: px, { c in
            c.addPath(thickArc(c, r: 250, 140, 330, w: 120)); c.setFillColor(rgb(0x5BF0FF)); c.fillPath()
        }, radius: px * 0.035)
        glass(ctx, thickArc(ctx, r: 250, 140, 400, w: 120))
        let prog = thickArc(ctx, r: 250, 140, 330, w: 64)
        linearFill(ctx, prog, grad([rgb(0x7CFFE4), rgb(0xFFFFFF), rgb(0xFFE08A)]), CGPoint(x: -250, y: 200), CGPoint(x: 250, y: -200))
        let core = CGPath(ellipseIn: CGRect(x: -105, y: -105, width: 210, height: 210), transform: nil)
        glass(ctx, core, tint: rgb(0xFFFFFF, 0.3))
        ctx.addPath(CGPath(ellipseIn: CGRect(x: -38, y: -38, width: 76, height: 76), transform: nil)); ctx.setFillColor(rgb(0xFFFFFF)); ctx.fillPath()
    }
}

// 2. 글래스 칩 — 보라 배경 위 유리 칩 + 흰 펄스
func g2(_ px: Int) -> CGImage {
    canvas(px, bg: [0xB06CFF, 0x6B3BEF, 0x3C1FB0]) { ctx, px in
        blurredBlob(ctx, px: px, { c in
            c.addPath(CGPath(ellipseIn: CGRect(x: -200, y: -200, width: 400, height: 400), transform: nil)); c.setFillColor(rgb(0xFF7AD9, 0.9)); c.fillPath()
        }, radius: px * 0.06)
        let pins = CGMutablePath()
        for o: CGFloat in [-110, 0, 110] {
            for (x, y, w, h) in [(o - 22, -330, 44, 90), (o - 22, 240, 44, 90), (-330, o - 22, 90, 44), (240, o - 22, 90, 44)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
                pins.addPath(CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: 22, cornerHeight: 22, transform: nil))
            }
        }
        glass(ctx, pins, tint: rgb(0xFFFFFF, 0.35), shadow: false)
        let chip = squircle(CGRect(x: -250, y: -250, width: 500, height: 500), n: 4.2)
        glass(ctx, chip)
        let pulse = CGMutablePath()
        pulse.addLines(between: [(-170, 20), (-80, 20), (-40, -110), (20, 130), (70, -40), (100, 20), (170, 20)].map { CGPoint(x: $0.0, y: $0.1) })
        ctx.saveGState(); ctx.setShadow(offset: .zero, blur: px * 0.02, color: rgb(0xFFFFFF, 0.9))
        ctx.addPath(pulse); ctx.setStrokeColor(rgb(0xFFFFFF)); ctx.setLineWidth(38); ctx.strokePath()
        ctx.restoreGState()
    }
}

// 3. 글래스 C — 브랜드 모노그램, 청록→파랑
func g3(_ px: Int) -> CGImage {
    canvas(px, bg: [0x2EE6C8, 0x14A8D6, 0x1660D8]) { ctx, px in
        blurredBlob(ctx, px: px, { c in
            c.addPath(CGPath(ellipseIn: CGRect(x: -70, y: -70, width: 140, height: 140), transform: nil)); c.setFillColor(rgb(0xFFFFFF)); c.fillPath()
        }, radius: px * 0.04)
        glass(ctx, thickArc(ctx, r: 230, 48, 312, w: 150))
        ctx.saveGState(); ctx.setShadow(offset: .zero, blur: px * 0.03, color: rgb(0xFFFFFF, 1))
        ctx.addPath(CGPath(ellipseIn: CGRect(x: -62, y: -62, width: 124, height: 124), transform: nil)); ctx.setFillColor(rgb(0xFFFFFF)); ctx.fillPath()
        ctx.restoreGState()
    }
}

// 4. 레이어 대시보드 — 겹친 유리 카드 + 막대 그래프·게이지
func g4(_ px: Int) -> CGImage {
    canvas(px, bg: [0xF6F7FB, 0xDDE3EE, 0xC9D2E3]) { ctx, px in
        blurredBlob(ctx, px: px, { c in
            c.addPath(CGPath(ellipseIn: CGRect(x: -260, y: -120, width: 300, height: 300), transform: nil)); c.setFillColor(rgb(0x3D8BFF)); c.fillPath()
            c.addPath(CGPath(ellipseIn: CGRect(x: 20, y: -60, width: 260, height: 260), transform: nil)); c.setFillColor(rgb(0xFF6A88)); c.fillPath()
        }, radius: px * 0.05)
        let back = squircle(CGRect(x: -270, y: -300, width: 460, height: 420), n: 4.5)
        glass(ctx, back, tint: rgb(0xFFFFFF, 0.35))
        let front = squircle(CGRect(x: -170, y: -150, width: 460, height: 440), n: 4.5)
        glass(ctx, front, tint: rgb(0xFFFFFF, 0.45))
        // 앞 카드: 게이지 + 막대
        ctx.saveGState(); ctx.translateBy(x: 60, y: 30)
        let track = thickArc(ctx, r: 120, 160, 380, w: 34)
        ctx.addPath(track); ctx.setFillColor(rgb(0x1B2440, 0.12)); ctx.fillPath()
        linearFill(ctx, thickArc(ctx, r: 120, 160, 320, w: 34), grad([rgb(0x34C759), rgb(0x0A84FF), rgb(0xBF5AF2)]),
                   CGPoint(x: -120, y: 80), CGPoint(x: 120, y: -80))
        ctx.restoreGState()
        for (i, h) in [70, 120, 95, 150].enumerated() {
            let x = -40 + CGFloat(i) * 60
            let bar = CGPath(roundedRect: CGRect(x: x, y: 250 - CGFloat(h) * 0.6 - 10, width: 34, height: CGFloat(h) * 0.6),
                             cornerWidth: 17, cornerHeight: 17, transform: nil)
            ctx.addPath(bar); ctx.setFillColor(rgb(i == 3 ? 0x0A84FF : 0x1B2440, i == 3 ? 1 : 0.22)); ctx.fillPath()
        }
    }
}

// 5. 레이어 대시보드 (다크) — 최종안
func g5(_ px: Int) -> CGImage {
    canvas(px, bg: [0x343A4D, 0x1A1E2A, 0x0C0E15]) { ctx, px in
        blurredBlob(ctx, px: px, { c in
            c.addPath(CGPath(ellipseIn: CGRect(x: -330, y: -340, width: 360, height: 360), transform: nil)); c.setFillColor(rgb(0x2F7BFF)); c.fillPath()
            c.addPath(CGPath(ellipseIn: CGRect(x: 60, y: 60, width: 320, height: 320), transform: nil)); c.setFillColor(rgb(0xB04DFF, 0.8)); c.fillPath()
        }, radius: px * 0.05)
        let back = squircle(CGRect(x: -280, y: -300, width: 470, height: 430), n: 4.5)
        glass(ctx, back, tint: rgb(0xFFFFFF, 0.10))
        let front = squircle(CGRect(x: -180, y: -160, width: 480, height: 460), n: 4.5)
        glass(ctx, front, tint: rgb(0x1C2233, 0.42))
        // 게이지
        ctx.saveGState(); ctx.translateBy(x: 60, y: 30)
        ctx.addPath(thickArc(ctx, r: 128, 160, 380, w: 44)); ctx.setFillColor(rgb(0xFFFFFF, 0.12)); ctx.fillPath()
        let prog = thickArc(ctx, r: 128, 160, 325, w: 44)
        ctx.saveGState(); ctx.setShadow(offset: .zero, blur: px * 0.02, color: rgb(0x5E8BFF, 0.8))
        ctx.addPath(prog); ctx.setFillColor(rgb(0x0A84FF)); ctx.fillPath(); ctx.restoreGState()
        linearFill(ctx, prog, grad([rgb(0x30D158), rgb(0x0A84FF), rgb(0xBF5AF2)]), CGPoint(x: -128, y: 90), CGPoint(x: 128, y: -90))
        ctx.restoreGState()
        // 막대 그래프
        for (i, h) in [70, 120, 95, 160].enumerated() {
            let x = -50 + CGFloat(i) * 68
            let bar = CGPath(roundedRect: CGRect(x: x, y: 262 - CGFloat(h) * 0.62 - 6, width: 40, height: CGFloat(h) * 0.62),
                             cornerWidth: 20, cornerHeight: 20, transform: nil)
            if i == 3 {
                ctx.saveGState(); ctx.setShadow(offset: .zero, blur: px * 0.015, color: rgb(0xBF5AF2, 0.9))
                ctx.addPath(bar); ctx.setFillColor(rgb(0xBF5AF2)); ctx.fillPath(); ctx.restoreGState()
            } else {
                ctx.addPath(bar); ctx.setFillColor(rgb(0xFFFFFF, 0.28)); ctx.fillPath()
            }
        }
    }
}

func png(_ img: CGImage) -> Data { NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])! }
let variants: [(Int) -> CGImage] = [g1, g2, g3, g4, g5]
let args = CommandLine.arguments
if args.count > 3, args[1] == "--export", let n = Int(args[2]), (1...variants.count).contains(n) {
    let f = variants[n - 1], dir = URL(fileURLWithPath: args[3])
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    for b in [16, 32, 128, 256, 512] {
        try! png(f(b)).write(to: dir.appendingPathComponent("icon_\(b)x\(b).png"))
        try! png(f(b * 2)).write(to: dir.appendingPathComponent("icon_\(b)x\(b)@2x.png"))
    }
    try! png(f(1024)).write(to: dir.appendingPathComponent("../AppIcon-1024.png"))
    exit(0)
}
let size = 420, gap = 30
let W = size * 4 + gap * 5, H = size + gap * 2 + 120
let sheet = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
sheet.setFillColor(rgb(0xECEEF3)); sheet.fill(CGRect(x: 0, y: 0, width: W, height: H))
let shown = args.count > 2 && args[2] == "--final" ? [g5, g5, g5, g5] : Array(variants.prefix(4))
for (i, f) in shown.enumerated() {
    sheet.draw(f(size), in: CGRect(x: gap + i * (size + gap), y: gap + 120, width: size, height: size))
    // 작은 크기 미리보기 (Dock 64px · 메뉴 32px)
    let x = gap + i * (size + gap) + size / 2
    sheet.draw(f(128), in: CGRect(x: x - 90, y: gap, width: 64, height: 64))
    sheet.draw(f(64), in: CGRect(x: x + 10, y: gap + 16, width: 32, height: 32))
}
try! png(sheet.makeImage()!).write(to: URL(fileURLWithPath: args.count > 1 ? args[1] : "glass.png"))
