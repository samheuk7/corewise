import Foundation
import Testing
@testable import CorewiseCore

@Suite("Translation")
struct TranslationTests {
    private let t = Translation(table: [
        "작업": "Work", "{1}+부하": "{1}+load", "{1}(부스트)": "{1} (boost)",
        "{1}시간 {2}분": "{1} h {2} min", "{1}분": "{1} min",
        "{1}까지 {2}개": "{2} up to {1}", "충전 제어 실패: {1}": "Charge control failed: {1}",
        "{1} 쓰기 권한 없음 (root 필요)": "No permission to write {1}",
    ])

    @Test func fillsValuesInAnyOrder() {
        #expect(t.text("{1}까지 {2}개", ["{2}", "3"]) == "3 up to {2}")
        #expect(t.text("없는 문구 {1}", ["1"]) == "없는 문구 1")
        #expect(Translation.fill("{a} {9} {", ["x"]) == "{a} {9} {")
    }

    @Test func translatesFinishedSentences() {
        #expect(t.translate("작업") == "Work")
        #expect(t.translate("작업+부하(부스트)") == "Work+load (boost)")
        #expect(t.translate("3시간 5분") == "3 h 5 min")
        #expect(t.translate("5분") == "5 min")
        // Special characters in the text are not read as a pattern, and values are translated too.
        #expect(t.translate("충전 제어 실패: BCLM 쓰기 권한 없음 (root 필요)") == "Charge control failed: No permission to write BCLM")
    }

    @Test func leavesUnknownTextAlone() {
        #expect(t.translate("모르는 문구") == "모르는 문구")
        #expect(t.translate("SSD 2 A") == "SSD 2 A")
        #expect(Translation().translate("작업") == "작업")
    }

    /// Every sentence the daemon can show must come out without Korean.
    @Test func daemonStatusIsFullyTranslated() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Resources/en.lproj/Localizable.strings")
        var table: [String: String] = [:]
        for line in try String(contentsOf: file, encoding: .utf8).split(separator: "\n") where line.hasPrefix("\"") {
            let parts = line.dropFirst().dropLast(2).components(separatedBy: "\" = \"")
            if parts.count == 2 { table[parts[0]] = parts[1] }
        }
        #expect(table.count > 600)
        let english = Translation(table: table)
        func check(_ s: String) {
            let out = english.translate(s)
            #expect(!out.unicodeScalars.contains { (0xAC00...0xD7A3).contains($0.value) }, "\(s) → \(out)")
        }
        for mode in FanMode.allCases {
            check(mode.title); check(mode.detail)
            for boost in [false, true] {
                for load in [0.0, 0.4, 0.7, 0.95] {
                    for cpu in [nil, 50, 120] as [Double?] {
                        var c = FanConfig()
                        c.mode = mode
                        c.boost = boost
                        check(Policy.demand(config: c, cpu: cpu, gpu: nil, load: load, curveOffset: 0, emergencyTemp: 97).1)
                    }
                }
            }
        }
        for s in ["80% 도달 — 충전 유지(과충전 방지)", "75~80% 구간 유지", "배터리 41°C — 고온 충전 일시정지",
                  "배터리 41°C — 50% 아래에서는 충전을 멈출 수 없음", "완충 진행 중 (1회)", "왼쪽 팬", "팬 3", "CPU 코어 4",
                  "방전 제어 실패: CH0I 쓰기 실패 (-536870207)", "1분 미만", "2시간", "2시간 5분"] { check(s) }
    }
}
