import Foundation

/// 홈 폴더에 있는 개발 도구 캐시. ~/Library/Caches 안의 캐시는 "사용자 캐시"에서 이미 찾으므로 넣지 않는다.
struct DevCache: Equatable, Sendable {
    var name: String
    var path: String
    var selected = true
    /// 이 조건(pgrep 인자)에 맞는 프로세스가 돌고 있으면 기본으로 선택하지 않음
    var busy: [String]?

    static let all: [DevCache] = [
        DevCache(name: "npm 캐시", path: ".npm/_cacache"),
        DevCache(name: "Bun 캐시", path: ".bun/install/cache"),
        DevCache(name: "pip 캐시", path: ".cache/pip"),
        DevCache(name: "uv 캐시", path: ".cache/uv"),
        DevCache(name: "Poetry 캐시", path: ".cache/pypoetry"),
        DevCache(name: "CocoaPods 저장소", path: ".cocoapods/repos"),
        DevCache(name: "Gradle 캐시", path: ".gradle/caches", busy: ["-f", "GradleDaemon"]),
        DevCache(name: "Gradle 배포판", path: ".gradle/wrapper/dists", busy: ["-f", "GradleDaemon"]),
        DevCache(name: "Cargo 패키지 캐시", path: ".cargo/registry/cache", busy: ["-x", "cargo"]),
        DevCache(name: "Cargo 패키지 소스", path: ".cargo/registry/src", busy: ["-x", "cargo"]),
        DevCache(name: "Cargo git 소스", path: ".cargo/git/checkouts", busy: ["-x", "cargo"]),
        DevCache(name: "Deno 캐시", path: ".cache/deno"),
        DevCache(name: "Dart 패키지 캐시", path: ".pub-cache/hosted"),
        DevCache(name: "Playwright 브라우저", path: ".cache/ms-playwright"),
        DevCache(name: "Puppeteer 브라우저", path: ".cache/puppeteer"),
        DevCache(name: "node-gyp 헤더", path: ".cache/node-gyp"),
        // 직접 만들어 넣은 패키지가 섞여 있을 수 있어 기본으로 선택하지 않음
        DevCache(name: "Maven 저장소 (직접 설치한 패키지가 있을 수 있음)", path: ".m2/repository", selected: false),
        DevCache(name: "NuGet 패키지 (직접 넣은 패키지가 있을 수 있음)", path: ".nuget/packages", selected: false),
    ]
}
