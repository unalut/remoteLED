import Foundation
import Darwin

enum LaunchAtLoginManager {
    static let label = LedProtocol.bundleIdentifier

    static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents", isDirectory: true)
            .appendingPathComponent("\(label).plist", isDirectory: false)
    }

    static var isEnabled: Bool {
        FileManager.default.fileExists(atPath: plistURL.path)
    }

    static func resolveAppBundlePath() -> String {
        let fm = FileManager.default
        let mainBundlePath = Bundle.main.bundlePath
        if mainBundlePath.hasSuffix(".app") {
            return URL(fileURLWithPath: mainBundlePath).standardizedFileURL.path
        }

        var candidateURLs: [URL] = []
        if let execURL = Bundle.main.executableURL {
            let dir = execURL.resolvingSymlinksInPath().deletingLastPathComponent()
            candidateURLs.append(dir.appendingPathComponent("RemoteLED.app"))
        }
        if let arg0 = CommandLine.arguments.first, !arg0.isEmpty {
            let argURL: URL
            if arg0.hasPrefix("/") {
                argURL = URL(fileURLWithPath: arg0)
            } else {
                argURL = URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent(arg0)
            }
            let dir = argURL.standardizedFileURL.deletingLastPathComponent()
            candidateURLs.append(dir.appendingPathComponent("RemoteLED.app"))
        }

        for candidate in candidateURLs {
            let path = candidate.standardizedFileURL.path
            if fm.fileExists(atPath: path) {
                return path
            }
        }

        let applicationsPath = "/Applications/RemoteLED.app"
        if fm.fileExists(atPath: applicationsPath) {
            return applicationsPath
        }

        return candidateURLs.first?.standardizedFileURL.path ?? applicationsPath
    }

    static func setEnabled(_ enabled: Bool) throws {
        let fm = FileManager.default
        if enabled {
            let dir = plistURL.deletingLastPathComponent()
            try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: nil)
            try writePlist(appPath: resolveAppBundlePath())
        } else {
            runLaunchctlBootout()
            if fm.fileExists(atPath: plistURL.path) {
                try fm.removeItem(at: plistURL)
            }
        }
    }

    static func syncPathIfEnabled() {
        let bundlePath = Bundle.main.bundlePath
        guard isEnabled, bundlePath.hasSuffix(".app") else { return }
        let standardizedBundle = URL(fileURLWithPath: bundlePath).standardizedFileURL.path

        guard let data = try? Data(contentsOf: plistURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
              let args = plist["ProgramArguments"] as? [String],
              args.last != standardizedBundle else {
            return
        }

        try? writePlist(appPath: standardizedBundle)
    }

    private static func writePlist(appPath: String) throws {
        let dict: [String: Any] = [
            "Label": label,
            "AssociatedBundleIdentifiers": [label],
            "ProgramArguments": ["/usr/bin/open", "-a", appPath],
            "LimitLoadToSessionType": "Aqua",
            "RunAtLoad": true,
            "KeepAlive": false
        ]
        let xmlData = try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
        try xmlData.write(to: plistURL, options: .atomic)
    }

    private static func runLaunchctlBootout() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = ["bootout", "gui/\(getuid())/\(label)"]
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        try? process.run()
        process.waitUntilExit()
    }
}
