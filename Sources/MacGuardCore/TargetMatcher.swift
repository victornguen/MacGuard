import Foundation

public enum TargetMatcher {
    private static let executableNames: Set<String> = [
        "assist",
        "assistcore",
        "assistd",
        "awremotemanagementdaemon",
        "awremotetunnelagent",
        "hubd"
    ]

    private static let launchdLabels: Set<String> = [
        "com.aetherpal.assist.core.plist",
        "com.aetherpal.assist.xpc.plist",
        "com.ws1.hub.hubd",
        "com.airwatch.airwatchd"
    ]

    public static func isTarget(executablePath: String) -> Bool {
        executableNames.contains((executablePath as NSString).lastPathComponent.lowercased())
    }

    public static func isTarget(launchdLabel: String) -> Bool {
        launchdLabels.contains(launchdLabel)
    }
}
