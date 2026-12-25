import Foundation
import Testing
@testable import CorewiseCore

/// Intel-like values so results don't depend on the CI runner's chip.
private let intel = (offset: 0.0, emergency: 97.0)
private let appleSilicon = (offset: 8.0, emergency: 105.0)

private func config(_ mode: FanMode, fixed: Double = 0.5, boost: Bool = false) -> FanConfig {
    var c = FanConfig()
    c.mode = mode
    c.fixedPercent = fixed
    c.boost = boost
    return c
}

/// Fan demand and curve label; values compare with a small tolerance.
private struct D: Equatable, CustomStringConvertible {
    let value: Double?
    let name: String
    init(_ value: Double?, _ name: String) { self.value = value; self.name = name }

    var description: String { "(\(value.map { String($0) } ?? "nil"), \(name))" }

    static func == (a: D, b: D) -> Bool {
        guard a.name == b.name else { return false }
        switch (a.value, b.value) {
        case (nil, nil): return true
        case let (x?, y?): return abs(x - y) < 1e-9
        default: return false
        }
    }
}

private func demand(_ mode: FanMode, cpu: Double?, gpu: Double? = nil, load: Double = 0,
                    fixed: Double = 0.5, boost: Bool = false,
                    machine: (offset: Double, emergency: Double) = intel) -> D {
    let (v, name) = Policy.demand(config: config(mode, fixed: fixed, boost: boost), cpu: cpu, gpu: gpu, load: load,
                                  curveOffset: machine.offset, emergencyTemp: machine.emergency)
    return D(v, name)
}

private func approx(_ a: Double?, _ b: Double) -> Bool {
    guard let a else { return false }
    return abs(a - b) < 1e-9
}

@Suite("Curve")
struct CurveTests {
    @Test func clampsOutsideTheCurve() {
        #expect(Curve.work.value(0) == 0)
        #expect(Curve.work.value(200) == 1)
        #expect(Curve.performance.value(10) == 0.25)
    }

    @Test func interpolatesBetweenPoints() {
        #expect(abs(Curve.work.value(67) - 0.275) < 1e-9)    // halfway between (62, .15) and (72, .4)
        #expect(abs(Curve.work.value(72) - 0.4) < 1e-9)
        #expect(abs(Curve.silent.value(82) - 0.175) < 1e-9)  // halfway between (78, 0) and (86, .35)
    }

    @Test func emptyCurveIsZero() {
        #expect(Curve(name: "x", points: []).value(80) == 0)
    }

    @Test(arguments: [Curve.silent, .work, .performance].map(\.name))
    func curvesAreMonotonicAndBounded(_ name: String) throws {
        let curve = try #require([Curve.silent, .work, .performance].first { $0.name == name })
        var prev = -1.0
        for t in stride(from: 20.0, through: 120.0, by: 0.5) {
            let v = curve.value(t)
            #expect(v >= 0 && v <= 1, "\(name) at \(t)°C = \(v)")
            #expect(v >= prev, "\(name) drops at \(t)°C")
            prev = v
        }
        #expect(curve.value(120) == 1, "\(name) must reach full speed")
    }

    @Test func modesAreOrderedQuietToAggressive() {
        for t in stride(from: 30.0, through: 100.0, by: 1) {
            #expect(Curve.silent.value(t) <= Curve.work.value(t) + 1e-9, "silent louder than work at \(t)")
            #expect(Curve.work.value(t) <= Curve.performance.value(t) + 1e-9, "work louder than performance at \(t)")
        }
    }
}

@Suite("Policy.demand")
struct PolicyTests {
    @Test func systemModeHandsBackControl() {
        #expect(demand(.system, cpu: 120) == D(nil, "시스템"))
    }

    @Test(arguments: [FanMode.silent, .smart, .work, .performance, .custom, .max, .fixed])
    func emergencyOverridesEveryManualMode(_ mode: FanMode) {
        // Even "fixed 0%" must go to full speed when overheating.
        #expect(demand(mode, cpu: 97, fixed: 0).value == 1)
        #expect(demand(mode, cpu: 40, gpu: 97, fixed: 0).value == 1)
        #expect(demand(mode, cpu: 105, fixed: 0, machine: appleSilicon).value == 1)
        #expect(demand(mode, cpu: 97, fixed: 0).name == "긴급 냉각")
    }

    @Test func maxAndFixed() {
        #expect(demand(.max, cpu: 30) == D(1, "최대"))
        #expect(demand(.fixed, cpu: 30, fixed: 0.3) == D(0.3, "고정"))
        #expect(demand(.fixed, cpu: 30, fixed: 1.7).value == 1)
        #expect(demand(.fixed, cpu: 30, fixed: -0.2).value == 0)
        // Max needs no sensor; fixed does, since without a temperature it can't detect overheating.
        #expect(demand(.max, cpu: nil) == D(1, "최대"))
        #expect(demand(.fixed, cpu: nil, fixed: 0) == D(nil, "센서 없음 → 시스템"))
    }

    @Test(arguments: [FanMode.silent, .smart, .work, .performance, .custom, .fixed])
    func missingSensorFallsBackToSystem(_ mode: FanMode) {
        #expect(demand(mode, cpu: nil) == D(nil, "센서 없음 → 시스템"))
    }

    @Test func silentStaysQuietUntil78() {
        #expect(demand(.silent, cpu: 70) == D(0, "조용히"))
        #expect(demand(.silent, cpu: 78).value == 0)
        #expect(approx(demand(.silent, cpu: 86).value, 0.35))
    }

    @Test func workAddsLoadFloor() {
        #expect(demand(.work, cpu: 40, load: 0.3) == D(0, "작업"))
        #expect(demand(.work, cpu: 40, load: 0.6) == D(0.25, "작업+부하"))
        #expect(demand(.work, cpu: 40, load: 0.8) == D(0.45, "작업+부하"))
        // The curve wins once it is above the floor.
        #expect(demand(.work, cpu: 90, load: 0.8).value == 1)
    }

    @Test func smartPicksCurveByLoad() {
        let idle = demand(.smart, cpu: 80, load: 0.2)
        #expect(idle == D(0.0875, "조용히"))
        #expect(demand(.smart, cpu: 80, load: 0.4).name == "작업")
        #expect(demand(.smart, cpu: 40, load: 0.7) == D(0.2, "작업+부하"))
        #expect(demand(.smart, cpu: 40, load: 0.9) == D(0.4, "작업+부하"))
    }

    @Test func smartBoostUsesPerformanceCurve() {
        #expect(demand(.smart, cpu: 40, load: 0.2, boost: true) == D(0.25, "고성능(부스트)"))
        // Boost only matters in smart mode.
        #expect(demand(.work, cpu: 40, load: 0.2, boost: true).name == "작업")
    }

    @Test func idleBoostAppStaysQuiet() {
        // Docker or Xcode merely being open must not spin the fans up.
        #expect(demand(.smart, cpu: 55, load: 0.05, boost: true) == D(0, "조용히"))
    }

    @Test func gpuGetsFiveDegreeMargin() {
        // GPU at 77°C is read as 72°C on the work curve.
        #expect(demand(.work, cpu: 50, gpu: 77) == D(0.4, "작업"))
        // The hotter of CPU and GPU wins.
        #expect(approx(demand(.work, cpu: 82, gpu: 50).value, 0.7))
    }

    @Test func appleSiliconCurvesAreShiftedUp() {
        // Apple Silicon runs 8°C hotter for the same fan output.
        for t in stride(from: 50.0, through: 95.0, by: 5) {
            #expect(demand(.work, cpu: t) == demand(.work, cpu: t + 8, machine: appleSilicon), "at \(t)°C")
        }
    }

    @Test func demandIsAlwaysWithinRange() {
        for mode in FanMode.allCases where mode != .system {
            for load in [0.0, 0.4, 0.7, 0.95] {
                for cpu in stride(from: 20.0, through: 110.0, by: 3) {
                    for gpu in [nil, 40.0, 90.0] as [Double?] {
                        guard let d = demand(mode, cpu: cpu, gpu: gpu, load: load).value else { continue }
                        #expect(d >= 0 && d <= 1, "\(mode) cpu \(cpu) gpu \(String(describing: gpu)) load \(load) → \(d)")
                    }
                }
            }
        }
    }
}

@Suite("Custom curve")
struct CustomCurveTests {
    private func demand(_ percents: [Double], cpu: Double, load: Double = 0,
                        machine: (offset: Double, emergency: Double) = intel) -> D {
        var c = config(.custom, boost: true)
        c.custom = CustomCurve(percents: percents)
        let (v, name) = Policy.demand(config: c, cpu: cpu, gpu: nil, load: load,
                                      curveOffset: machine.offset, emergencyTemp: machine.emergency)
        return D(v, name)
    }

    @Test func followsTheUsersPoints() {
        let p = [0.1, 0.2, 0.4, 0.6, 0.9]
        #expect(demand(p, cpu: 40) == D(0.1, "내 커브"))
        #expect(demand(p, cpu: 65) == D(0.3, "내 커브"))
        #expect(demand(p, cpu: 95) == D(0.9, "내 커브"))
        // Load and boost apps add nothing on top of what the user chose.
        #expect(demand(p, cpu: 40, load: 0.95) == D(0.1, "내 커브"))
        // The temperatures mean what the screen says on every chip.
        #expect(demand(p, cpu: 65, machine: appleSilicon) == D(0.3, "내 커브"))
    }

    @Test func zeroCurveStillCoolsInAnEmergency() {
        #expect(demand([0, 0, 0, 0, 0], cpu: 90).value == 0)
        #expect(demand([0, 0, 0, 0, 0], cpu: 97) == D(1, "긴급 냉각"))
    }

    @Test func sanitizesBadValues() {
        #expect(CustomCurve(percents: [-1, 0.5, 0.2, 3, 0.1]).percents == [0, 0.5, 0.5, 1, 1])
        #expect(CustomCurve(percents: [0.5]).percents == CustomCurve().percents)
        #expect(CustomCurve(percents: [0, .nan, 0, 0, 0]).percents == CustomCurve().percents)
    }

    @Test func movingOnePointKeepsTheCurveRising() {
        var c = CustomCurve(percents: [0, 0.2, 0.4, 0.6, 0.8])
        c.set(2, 0.7)
        #expect(c.percents == [0, 0.2, 0.7, 0.7, 0.8])
        c.set(3, 0.1)
        #expect(c.percents == [0, 0.1, 0.1, 0.1, 0.8])
        c.set(9, 1)
        #expect(c.percents == [0, 0.1, 0.1, 0.1, 0.8])
    }
}

@Suite("LoadGate")
struct LoadGateTests {
    @Test func risesAtOnceAndFallsAfterHold() {
        var g = FanLoadGates().smart
        #expect(g.update(0.31) == 1)
        #expect(g.update(0.90) == 3)
        for _ in 1..<LoadGate.holdSeconds { #expect(g.update(0.1) == 3) }
        #expect(g.update(0.1) == 2)          // one level at a time
    }

    @Test func loadAroundTheThresholdDoesNotFlap() {
        // 20-40% every 10 s switched the curve 59 times in 10 minutes before the gate.
        var g = FanLoadGates().smart
        var switches = 0, last = 0
        for s in 0..<600 {
            let level = g.update(0.3 + 0.1 * sin(Double(s) / 10 * 2 * .pi))
            if level != last { switches += 1; last = level }
        }
        #expect(switches == 1)
    }

    @Test func shortDipDoesNotCount() {
        var g = FanLoadGates().boost
        _ = g.update(0.5)
        for _ in 0..<10 { _ = g.update(0) }
        _ = g.update(0.12)                    // back above the leave threshold: start counting again
        for _ in 0..<10 { #expect(g.update(0) == 1) }
    }

    @Test func matchesInstantLevelsWhenRising() {
        for l in stride(from: 0.0, through: 1.0, by: 0.01) {
            var g = FanLoadGates()
            #expect(g.update(l) == FanLoad.instant(l))
        }
    }
}
