import XCTest
@testable import CorewiseCleanup

final class AppFilesTests: XCTestCase {
    func testOtherCopyOfTheSameApp() {
        let installed = [(id: "com.example.App", path: "/Applications/App.app"), (id: "com.example.Other", path: "/Applications/Other.app")]
        XCTAssertFalse(AppFiles.hasOtherCopy(id: "com.example.App", path: "/Applications/App.app", installed: installed))
        XCTAssertTrue(AppFiles.hasOtherCopy(id: "com.example.app", path: "/Applications/Old/App.app", installed: installed))
    }

    func testFindsFilesOfApp() {
        for name in ["com.example.App", "com.example.app.plist", "com.example.App.helper", "TEAM123.com.example.App"] {
            XCTAssertTrue(AppFiles.belongs(name, to: "com.example.App", installed: ["com.example.App"]), name)
        }
        for name in ["com.example.Apple", "com.example", "App"] {
            XCTAssertFalse(AppFiles.belongs(name, to: "com.example.App", installed: ["com.example.App"]), name)
        }
    }

    func testKeepsFilesOfMoreSpecificInstalledApp() {
        let installed = ["com.google.Chrome", "com.google.Chrome.canary"]
        XCTAssertFalse(AppFiles.belongs("com.google.Chrome.canary", to: "com.google.Chrome", installed: installed))
        XCTAssertFalse(AppFiles.belongs("com.google.Chrome.canary.plist", to: "com.google.Chrome", installed: installed))
        XCTAssertTrue(AppFiles.belongs("com.google.Chrome.canary.plist", to: "com.google.Chrome.canary", installed: installed))
        XCTAssertTrue(AppFiles.belongs("com.google.Chrome.plist", to: "com.google.Chrome", installed: installed))
    }

    func testAbandonedLaunchItems() {
        let gone: (String) -> Bool = { $0.hasPrefix("/gone") }
        XCTAssertTrue(AppFiles.isAbandoned(program: "/gone/tool", arguments: [], isGone: gone))
        XCTAssertTrue(AppFiles.isAbandoned(program: nil, arguments: ["/usr/bin/open", "/gone/A.app"], isGone: gone))
        XCTAssertTrue(AppFiles.isAbandoned(program: nil, arguments: ["/bin/sh", "/gone/run.sh"], isGone: gone))
        XCTAssertFalse(AppFiles.isAbandoned(program: "/opt/tool", arguments: ["tool", "/gone/config"], isGone: gone))
    }

    func testUncertainLaunchItemsAreNotAbandoned() {
        let gone: (String) -> Bool = { $0.hasPrefix("/gone") }
        XCTAssertFalse(AppFiles.isAbandoned(program: nil, arguments: ["/bin/sh", "-c", "/gone/run.sh --flag"], isGone: gone))
        XCTAssertFalse(AppFiles.isAbandoned(program: nil, arguments: ["/bin/bash", "-lc", "/gone/run.sh"], isGone: gone))
        XCTAssertFalse(AppFiles.isAbandoned(program: nil, arguments: ["tool", "/gone/log"], isGone: gone))
        XCTAssertFalse(AppFiles.isAbandoned(program: nil, arguments: [], isGone: gone))
    }

    func testGoneOnlyWhenCertain() {
        XCTAssertTrue(AppFiles.isGone("/no/such/file"))
        XCTAssertFalse(AppFiles.isGone("/bin/sh"))
        XCTAssertFalse(AppFiles.isGone("/Volumes/not-connected/tool"))
    }
}
