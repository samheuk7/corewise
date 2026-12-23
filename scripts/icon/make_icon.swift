// Corewise 앱 아이콘 생성기 — 계기판 게이지 + CPU 칩 + 펄스 그래프
// 사용: make_icon <iconset 폴더> [스타일 1|2|3]   ·   make_icon --preview <출력.png>
import AppKit

func rgb(_ h: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a)
}
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let rad = CGFloat.pi / 180

func lerp(_ a: UInt32, _ b: UInt32, _ t: CGFloat) -> CGColor {
    func ch(_ v: UInt32, _ s: UInt32) -> CGFloat { CGFloat(v >> s & 255) / 255 }
    return CGColor(srgbRed: ch(a, 16) + (ch(b, 16) - ch(a, 16)) * t, green: ch(a, 8) + (ch(b, 8) - ch(a, 8)) * t,
                   blue: ch(a, 0) + (ch(b, 0) - ch(a, 0)) * t, alpha: 1)
}

/// 여러 색을 따라 부드럽게 변하는 호 (짧은 조각을 이어 그림)
func gradientArc(_ ctx: CGContext, r: CGFloat, from a0: CGFloat, to a1: CGFloat, width: CGFloat, stops: [UInt32]) {
    let n = 120
    ctx.setLineWidth(width); ctx.setLineCap(.butt)
    for i in 0..<n {
        let t0 = CGFloat(i) / CGFloat(n), t1 = CGFloat(i + 1) / CGFloat(n)
        let seg = t0 * CGFloat(stops.count - 1)
        let idx = min(Int(seg), stops.count - 2)
        ctx.setStrokeColor(lerp(stops[idx], stops[idx + 1], seg - CGFloat(idx)))
        ctx.addArc(center: .zero, radius: r, startAngle: (a0 + (a1 - a0) * t0) * rad, endAngle: (a0 + (a1 - a0) * t1 + 0.4) * rad, clockwise: false)
        ctx.strokePath()
    }
    // 둥근 끝
    for (a, c) in [(a0, stops.first!), (a1, stops.last!)] {
        ctx.setFillColor(rgb(c))
        ctx.fillEllipse(in: CGRect(x: r * cos(a * rad) - width / 2, y: r * sin(a * rad) - width / 2, width: width, height: width))
    }
}

func linear(_ ctx: CGContext, _ rect: CGRect, _ top: UInt32, _ bottom: UInt32) {
    let g = CGGradient(colorsSpace: cs, colors: [rgb(top), rgb(bottom)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(g, start: CGPoint(x: rect.midX, y: rect.minY), end: CGPoint(x: rect.midX, y: rect.maxY), options: [])
}

struct Style {
    var bgTop: UInt32, bgBottom: UInt32
    var track: CGColor
    var gauge: [UInt32]
    var chipTop: UInt32, chipBottom: UInt32, chipStroke: UInt32, pins: UInt32
    var pulse: UInt32, glow: Bool
    var ticks: CGColor?
    var needle: UInt32?
}

let styles: [Int: Style] = [
    // 1. 프리미엄 다크: 깊은 남색 그라데이션 + 연속 그라데이션 게이지 + 빛나는 펄스
    1: Style(bgTop: 0x1E2A4A, bgBottom: 0x0A0E1A, track: rgb(0xFFFFFF, 0.07), gauge: [0x2EC4B6, 0x8BD17C, 0xF4C152, 0xF4A261, 0xE63946],
             chipTop: 0x2A3754, chipBottom: 0x172036, chipStroke: 0x7FA3D9, pins: 0x7FA3D9, pulse: 0x5EF2DC, glow: true,
             ticks: rgb(0xFFFFFF, 0.35), needle: nil),
    // 2. 라이트: 밝은 실버 배경 + 선명한 게이지 + 다크 칩
    2: Style(bgTop: 0xFFFFFF, bgBottom: 0xDCE3EE, track: rgb(0x0B1220, 0.07), gauge: [0x14B8A6, 0x84CC16, 0xF59E0B, 0xEF4444],
             chipTop: 0x24324F, chipBottom: 0x0F172A, chipStroke: 0x0F172A, pins: 0x64748B, pulse: 0x2DD4BF, glow: false,
             ticks: rgb(0x0B1220, 0.25), needle: nil),
    // 3. 볼드: 블루→퍼플 배경 + 흰 게이지·칩 + 바늘
    3: Style(bgTop: 0x4F7CFF, bgBottom: 0x7B3FE4, track: rgb(0xFFFFFF, 0.22), gauge: [0xFFFFFF, 0xFFFFFF],
             chipTop: 0xFFFFFF, chipBottom: 0xE9E6FF, chipStroke: 0xFFFFFF, pins: 0xFFFFFF, pulse: 0x6A4DF0, glow: false,
             ticks: nil, needle: 0xFFD166),
]

func render(_ px: Int, _ st: Style) -> CGImage {
    let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let k = CGFloat(px) / 1024
    ctx.translateBy(x: 0, y: CGFloat(px)); ctx.scaleBy(x: k, y: -k)
    ctx.setLineJoin(.round)

    // 배경 (macOS 그리드 824px) + 은은한 그림자
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let path = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 10), blur: 28, color: rgb(0x000000, 0.35))
    ctx.addPath(path); ctx.setFillColor(rgb(st.bgBottom)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState(); ctx.addPath(path); ctx.clip(); linear(ctx, body, st.bgTop, st.bgBottom); ctx.restoreGState()

    let s: CGFloat = 824 / 160
    ctx.translateBy(x: 512, y: 512); ctx.scaleBy(x: s, y: s)

    // 게이지
    let R: CGFloat = 58, W: CGFloat = 10, a0: CGFloat = 140, a1: CGFloat = 400
    ctx.setLineCap(.round); ctx.setLineWidth(W)
    ctx.addArc(center: .zero, radius: R, startAngle: a0 * rad, endAngle: a1 * rad, clockwise: false)
    ctx.setStrokeColor(st.track); ctx.strokePath()
    let value: CGFloat = 0.62
    let av = a0 + (a1 - a0) * value
    gradientArc(ctx, r: R, from: a0, to: av, width: W, stops: st.gauge)
    if let t = st.ticks {
        ctx.setStrokeColor(t); ctx.setLineWidth(1.6); ctx.setLineCap(.round)
        for i in 0...10 {
            let a = (a0 + (a1 - a0) * CGFloat(i) / 10) * rad
            let r1: CGFloat = i % 5 == 0 ? 45 : 47.5
            ctx.move(to: CGPoint(x: r1 * cos(a), y: r1 * sin(a))); ctx.addLine(to: CGPoint(x: 50 * cos(a), y: 50 * sin(a)))
        }
        ctx.strokePath()
    }
    // 게이지 끝 표시점
    let tip = CGPoint(x: R * cos(av * rad), y: R * sin(av * rad))
    ctx.setFillColor(rgb(0xFFFFFF)); ctx.fillEllipse(in: CGRect(x: tip.x - 7.5, y: tip.y - 7.5, width: 15, height: 15))
    ctx.setFillColor(lerp(st.gauge[st.gauge.count - 2], st.gauge.last!, 0.3))
    if st.gauge.first == 0xFFFFFF { ctx.setFillColor(rgb(st.needle ?? 0xFFD166)) }
    ctx.fillEllipse(in: CGRect(x: tip.x - 3.5, y: tip.y - 3.5, width: 7, height: 7))

    // 칩 핀 (변당 3개)
    ctx.setStrokeColor(rgb(st.pins, 0.9)); ctx.setLineWidth(4.2); ctx.setLineCap(.round)
    for o: CGFloat in [-13, 0, 13] {
        for (x0, y0, x1, y1) in [(o, -27, o, -35), (o, 27, o, 35), (-27, o, -35, o), (27, o, 35, o)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
            ctx.move(to: CGPoint(x: x0, y: y0)); ctx.addLine(to: CGPoint(x: x1, y: y1))
        }
    }
    ctx.strokePath()
    // 칩 본체 (그라데이션 + 테두리)
    let chipRect = CGRect(x: -28, y: -28, width: 56, height: 56)
    let chip = CGPath(roundedRect: chipRect, cornerWidth: 11, cornerHeight: 11, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 2), blur: 6, color: rgb(0x000000, 0.35))
    ctx.addPath(chip); ctx.setFillColor(rgb(st.chipBottom)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState(); ctx.addPath(chip); ctx.clip(); linear(ctx, chipRect, st.chipTop, st.chipBottom); ctx.restoreGState()
    ctx.addPath(chip); ctx.setStrokeColor(rgb(st.chipStroke, 0.55)); ctx.setLineWidth(1.6); ctx.strokePath()

    // 펄스 그래프
    let pts: [CGPoint] = [(-20, 3), (-10, 3), (-5, -12), (2, 15), (8, -4), (12, 3), (20, 3)].map { CGPoint(x: $0.0, y: $0.1) }
    ctx.setLineCap(.round)
    if st.glow {
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 8, color: rgb(st.pulse, 0.9))
        ctx.addLines(between: pts); ctx.setStrokeColor(rgb(st.pulse)); ctx.setLineWidth(4.2); ctx.strokePath()
        ctx.restoreGState()
    }
    ctx.addLines(between: pts); ctx.setStrokeColor(rgb(st.pulse)); ctx.setLineWidth(4.2); ctx.strokePath()

    return ctx.makeImage()!
}

func png(_ img: CGImage) -> Data { NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])! }

let args = CommandLine.arguments
if args.count > 2, args[1] == "--preview" {
    // 3종 비교 이미지
    let size = 512, gap = 24
    let w = size * 3 + gap * 4, h = size + gap * 2
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(rgb(0xF2F2F5)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    for i in 1...3 {
        ctx.draw(render(size, styles[i]!), in: CGRect(x: gap + (i - 1) * (size + gap), y: gap, width: size, height: size))
    }
    try! png(ctx.makeImage()!).write(to: URL(fileURLWithPath: args[2]))
    exit(0)
}

let dir = URL(fileURLWithPath: args[1])
let st = styles[args.count > 2 ? Int(args[2]) ?? 1 : 1]!
try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try! png(render(base, st)).write(to: dir.appendingPathComponent("icon_\(base)x\(base).png"))
    try! png(render(base * 2, st)).write(to: dir.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
try! png(render(1024, st)).write(to: dir.appendingPathComponent("../AppIcon-1024.png"))
