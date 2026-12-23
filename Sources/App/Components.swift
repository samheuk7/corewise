import SwiftUI

struct Sparkline: View {
    var values: [Double]
    var maxValue: Double? = nil
    var color: Color = .accentColor

    var body: some View {
        GeometryReader { g in
            let top = max(maxValue ?? (values.max() ?? 1), 0.0001)
            let pts = values.enumerated().map { i, v in
                CGPoint(x: values.count > 1 ? g.size.width * CGFloat(i) / CGFloat(values.count - 1) : 0,
                        y: g.size.height * (1 - CGFloat(min(v, top) / top)))
            }
            ZStack {
                Path { p in
                    guard let f = pts.first else { return }
                    p.move(to: CGPoint(x: f.x, y: g.size.height)); pts.forEach { p.addLine(to: $0) }
                    p.addLine(to: CGPoint(x: pts.last!.x, y: g.size.height)); p.closeSubpath()
                }.fill(color.opacity(0.15))
                Path { p in
                    guard let f = pts.first else { return }
                    p.move(to: f); pts.dropFirst().forEach { p.addLine(to: $0) }
                }.stroke(color, lineWidth: 1.3)
            }
        }
    }
}

struct Bar: View {
    var value: Double
    var color: Color = .accentColor
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule().fill(color).frame(width: g.size.width * CGFloat(min(1, max(0, value))))
            }
        }
        .frame(height: 6)
    }
}

/// 그래픽카드 모양 아이콘. SF Symbols에 알맞은 그림이 없어 직접 그린다.
enum GPUIcon {
    static let name = "corewise.gpu"

    /// 18×13 좌표에 그린 뒤 폭에 맞춰 줄인다. 템플릿 이미지라 주변 글자색을 따라간다.
    static func image(width: CGFloat) -> NSImage {
        let scale = width / 18
        let image = NSImage(size: NSSize(width: width, height: 13 * scale), flipped: true) { _ in
            let transform = NSAffineTransform()
            transform.scale(by: scale)
            transform.concat()
            NSColor.black.set()

            // 왼쪽 고정 브래킷
            let bracket = NSBezierPath()
            bracket.move(to: NSPoint(x: 0.7, y: 0.8))
            bracket.line(to: NSPoint(x: 2.2, y: 0.8))
            bracket.line(to: NSPoint(x: 2.2, y: 12.3))
            bracket.lineWidth = 1.3
            bracket.lineCapStyle = .round
            bracket.lineJoinStyle = .round
            bracket.stroke()

            // 기판과 팬 두 개
            let board = NSBezierPath(roundedRect: NSRect(x: 2.2, y: 2.2, width: 15.1, height: 7.8), xRadius: 1.4, yRadius: 1.4)
            board.lineWidth = 1.3
            board.stroke()
            for x in [6.4, 13.1] {
                let fan = NSBezierPath(ovalIn: NSRect(x: x - 2, y: 4.1, width: 4, height: 4))
                fan.lineWidth = 1.2
                fan.stroke()
            }

            // 슬롯 단자
            NSBezierPath(rect: NSRect(x: 4.6, y: 10.6, width: 7.4, height: 1.6)).fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "GPU"
        return image
    }
}

/// 이름에 맞는 아이콘. GPU만 직접 그린 그림이고 나머지는 SF Symbols다.
func iconImage(_ name: String, width: CGFloat = 18) -> Image {
    name == GPUIcon.name ? Image(nsImage: GPUIcon.image(width: width)) : Image(systemName: name)
}

/// 요약 타일 — 모든 타일이 같은 크기·구성(제목 / 값 / 보조 / 그래프 또는 막대)
struct Tile: View {
    var icon: String? = nil
    var title: String
    var value: String
    var sub: String? = nil
    var history: [Double] = []
    var maxValue: Double? = nil
    var ratio: Double? = nil
    var color: Color = .accentColor
    static let height: CGFloat = 96

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                if let icon { iconImage(icon).foregroundStyle(color).frame(width: icon == GPUIcon.name ? 18 : 14) }
                Text(title).lineLimit(1)
            }
            .font(.caption).foregroundStyle(.secondary)
            Text(value).font(.system(.title3, design: .rounded).weight(.semibold)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(sub ?? " ").font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            Group {
                if !history.isEmpty {
                    Sparkline(values: history, maxValue: maxValue, color: color)
                } else if let ratio {
                    VStack { Spacer(); Bar(value: ratio, color: color) }
                } else {
                    Color.clear
                }
            }
            .frame(height: 20)
        }
        .padding(8)
        .frame(maxWidth: .infinity, minHeight: Tile.height, maxHeight: Tile.height, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.quaternary.opacity(0.5)))
    }
}

struct Row: View {
    var label: String
    var value: String
    var body: some View {
        HStack { Text(label).foregroundStyle(.secondary); Spacer(); Text(value).monospacedDigit() }
    }
}

func tempColor(_ t: Double?) -> Color {
    guard let t else { return .secondary }
    return t >= 92 ? .red : t >= 80 ? .orange : .primary
}

func loadColor(_ r: Double) -> Color { r >= 0.85 ? .red : r >= 0.6 ? .orange : .accentColor }
