import Foundation
import Testing
@testable import CorewiseCore

@Suite("Apple Silicon SMC 쓰기 잠금")
struct AppleSiliconGateTests {
    @Test func intelAlwaysWrites() {
        #expect(Machine.smcWritesAllowed(appleSilicon: false, optedIn: false))
        #expect(Machine.smcWritesAllowed(appleSilicon: false, optedIn: true))
    }

    @Test func appleSiliconOnlyWhenOptedIn() {
        #expect(!Machine.smcWritesAllowed(appleSilicon: true, optedIn: false))
        #expect(Machine.smcWritesAllowed(appleSilicon: true, optedIn: true))
    }
}
