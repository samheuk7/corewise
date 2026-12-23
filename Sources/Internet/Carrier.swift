import Foundation

/// 값과 함께 출처, 확인 날짜, 공식 확인 여부를 담는다.
struct Sourced<T: Codable & Equatable>: Codable, Equatable {
    var value: T
    var source: String?
    var checkedOn: String?
    var verified: Bool
}

struct Carrier: Codable, Identifiable {
    var id: String
    var name: String
    var supportPhone: Sourced<String>
    /// 휴대폰에서 걸 번호가 다를 때만 있다
    var dialFromMobile: Sourced<String>?
    var speedTestURL: Sourced<URL>?
    /// 키는 요금제 속도(Mbps)
    var minimumMbps: Sourced<[String: Int]>

    static func load(from url: URL) throws -> [Carrier] {
        try JSONDecoder().decode([Carrier].self, from: Data(contentsOf: url))
    }
}
