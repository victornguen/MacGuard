import XCTest
@testable import MacGuardCore

final class TargetMatcherTests: XCTestCase {
    func testExecutableBasenamesMatchExactly() {
        let paths = [
            "/Applications/Assist.app/Contents/MacOS/Assist",
            "/Applications/Assist.app/Contents/Resources/Core/AssistCore",
            "assistd",
            "awremotemanagementdaemon",
            "awremotetunnelagent",
            "/Library/Application Support/AirWatch/hubd"
        ]

        for path in paths {
            XCTAssertTrue(TargetMatcher.isTarget(executablePath: path), path)
        }
    }

    func testSimilarNamesDoNotMatch() {
        let paths = ["assistantd", "/usr/libexec/assistantd", "AssistCore.helper", "myassistd"]

        for path in paths {
            XCTAssertFalse(TargetMatcher.isTarget(executablePath: path), path)
        }
    }

    func testLaunchdLabelsMatchExactly() {
        let labels = [
            "com.aetherpal.assist.core.plist",
            "com.aetherpal.assist.xpc.plist",
            "com.ws1.hub.hubd",
            "com.airwatch.airwatchd"
        ]

        for label in labels {
            XCTAssertTrue(TargetMatcher.isTarget(launchdLabel: label), label)
        }

        XCTAssertFalse(TargetMatcher.isTarget(launchdLabel: "com.apple.assistant_service"))
        XCTAssertFalse(TargetMatcher.isTarget(launchdLabel: "prefix.com.ws1.hub.hubd"))
    }
}
