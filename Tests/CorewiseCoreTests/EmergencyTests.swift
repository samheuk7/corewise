import Foundation
import Testing
@testable import CorewiseCore

/// Fixed thresholds so results do not depend on the Mac running the tests.
private let intel = (offset: 0.0, emergency: 97.0)

private func fixedZero() -> FanConfig {
    var c = FanConfig()
    c.mode = .fixed
    c.fixedPercent = 0
    return c
}

private func demand(cpu: Double?, gpu: Double? = nil, rawCPU: Double? = nil, rawGPU: Double? = nil) -> Double? {
    Policy.demand(config: fixedZero(), cpu: cpu, gpu: gpu, load: 0, rawCPU: rawCPU, rawGPU: rawGPU,
                  curveOffset: intel.offset, emergencyTemp: intel.emergency).0
}

/// The daemon smooths temperatures (fast up, slow down), so one sample can already be over the limit
/// while the smoothed value is not. Emergency cooling also looks at the raw sample.
@Suite("Emergency cooling — raw temperature")
struct RawEmergencyTests {
    @Test func triggersOnRawSpikeBeforeSmoothedValueCatchesUp() {
        #expect(demand(cpu: 90, rawCPU: 97) == 1)
        #expect(demand(cpu: 90, gpu: 80, rawGPU: 98) == 1)
        #expect(demand(cpu: 90, rawCPU: 96) == 0)
    }

    @Test func staysBelowThreshold() {
        #expect(demand(cpu: 96.9, gpu: 96.9, rawCPU: 96.9, rawGPU: 96.9) == 0)
    }

    @Test func isEmergencyIgnoresMissingSensors() {
        #expect(!Policy.isEmergency(cpu: nil, gpu: nil, threshold: 97))
        #expect(Policy.isEmergency(cpu: nil, gpu: nil, rawCPU: 97, threshold: 97))
    }
}
