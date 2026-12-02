import Foundation

enum LauncherUpdates {
    static let releasesURL = URL(string: "https://github.com/PipeKnight/mac32-game-launcher/releases")!

    struct Release: Decodable, Sendable {
        let tag_name: String
        let draft: Bool
        let prerelease: Bool

        var version: [Int]? {
            guard !draft, !prerelease, tag_name.first == "v" else { return nil }
            return LauncherUpdates.version(String(tag_name.dropFirst()))
        }

        var url: URL {
            LauncherUpdates.releasesURL.appending(path: "tag").appending(path: tag_name)
        }
    }

    enum Result: Sendable {
        case available(Release)
        case current
        case noRelease

        var message: String {
            switch self {
            case .available(let release): "Mac32 Game Launcher \(release.tag_name.dropFirst()) is available."
            case .current: "No published stable release is newer than this launcher."
            case .noRelease: "The private repository has no published stable release yet."
            }
        }
    }

    static func check(currentVersion: String) throws -> Result {
        let cli = ["/opt/homebrew/bin/gh", "/usr/local/bin/gh", "/opt/local/bin/gh"].first {
            FileManager.default.isExecutableFile(atPath: $0)
        }
        guard let cli else {
            throw LauncherError("Install GitHub CLI and sign in to a GitHub account with access to the private launcher repository.")
        }

        let request = Process()
        let output = Pipe()
        request.executableURL = URL(fileURLWithPath: cli)
        request.arguments = ["api", "--hostname", "github.com", "--paginate", "--slurp",
                             "repos/PipeKnight/mac32-game-launcher/releases?per_page=100"]
        var environment = ProcessInfo.processInfo.environment
        environment["GH_PROMPT_DISABLED"] = "1"
        environment["GH_NO_UPDATE_NOTIFIER"] = "1"
        environment.removeValue(forKey: "GH_DEBUG")
        request.environment = environment
        request.standardInput = FileHandle.nullDevice
        request.standardOutput = output
        request.standardError = FileHandle.nullDevice
        try request.run()
        let deadline = DispatchWorkItem {
            if request.isRunning { request.terminate() }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + 20, execute: deadline)
        defer { deadline.cancel() }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        request.waitUntilExit()
        guard request.terminationReason == .exit else {
            throw LauncherError("GitHub did not finish responding. Try again.")
        }
        guard request.terminationStatus == 0 else {
            throw LauncherError("Couldn’t read private releases. Check your connection and GitHub CLI sign-in.")
        }
        return try result(from: data, currentVersion: currentVersion)
    }

    static func result(from data: Data, currentVersion: String) throws -> Result {
        guard let current = version(currentVersion) else {
            throw LauncherError("This launcher build has an invalid version.")
        }
        let pages = try JSONDecoder().decode([[Release]].self, from: data)
        let releases = pages.joined().compactMap { release in
            release.version.map { (version: $0, release: release) }
        }
        guard let latest = releases.max(by: { $0.version.lexicographicallyPrecedes($1.version) }) else {
            return .noRelease
        }
        return current.lexicographicallyPrecedes(latest.version) ? .available(latest.release) : .current
    }

    private static func version(_ text: String) -> [Int]? {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        let numbers = parts.compactMap { part -> Int? in
            guard part.utf8.allSatisfy({ (48...57).contains($0) }),
                  part.count == 1 || part.first != "0" else { return nil }
            return Int(part)
        }
        return numbers.count == 3 ? numbers : nil
    }
}
