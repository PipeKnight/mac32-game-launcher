import CryptoKit
import Foundation

struct GameProfile: Equatable, Sendable {
    let name: String
    let steamID: String
    let bundleID: String
    let version: String
    let build: String
    let executable: String
    let sha256: String
    let companion: String?
    let companionSHA256: String?
    let adjacentData: String?
    let environment: [String: String]
    let playtest: String
    let recommendedSettings: String

    static let supported: [Self] = [
        .init(
            name: "GRID 2", steamID: "44350", bundleID: "com.feralinteractive.grid2reloaded",
            version: "1.0", build: "60249.16319", executable: "Grid 2",
            sha256: "f7f456ce5ed7060e00be071d731301e383619edf34a106dc220cdcb0c806d808",
            companion: nil, companionSHA256: nil, adjacentData: "Grid2Data",
            environment: ["MAC32_NATIVE_CARBON_QUEUE": "1", "MAC32_GRID2_COMPAT_STARTUP": "1"],
            playtest: "Completed an offline event and reloaded the Steam profile.",
            recommendedSettings: """
                Use Low quality with Cloth and Water on Low. The M4 benchmark used 1920 × 1080, \
                VSync off and multisampling off. The optional launcher switch disables Cloth \
                and Water tessellation in an existing settings file. It keeps your resolution \
                and the rest of your graphics settings.
                """
        ),
        .init(
            name: "Borderlands: The Pre-Sequel", steamID: "261640",
            bundleID: "com.aspyr.borderlandspresequel.steam",
            version: "1.0.7", build: "133511", executable: "BorderlandsPreSequel",
            sha256: "a08e245ff7ff614ddbc13937a5372f38cd5fb5cf628eec5b2f7af4418ebad1d3",
            companion: "BorderlandsPreSequelsub",
            companionSHA256: "1adbf1c7fcb5aaa8f5abc0444be27fb3dc688ffb12cea4104531e00c27b5b415",
            adjacentData: nil, environment: [:],
            playtest: "Played Welcome to Helios and reloaded the saved mission checkpoint.",
            recommendedSettings: """
                1024 × 768 was tested on M4 in Welcome to Helios. You can try a higher \
                resolution in Video Options; no higher resolution or antialiasing preset \
                has been verified yet.
                """
        ),
        .init(
            name: "Colin McRae Rally", steamID: "287340",
            bundleID: "unity.Codemasters Software Ltd.Colin McRae Rally",
            version: "Unity Player version 4.3.4f1", build: "4.3.4f1", executable: "Colin McRae Rally",
            sha256: "98eb0f3ede950c55076e407b31d169df41bc52c2eceb616ddcae76d68dc245f1",
            companion: nil, companionSHA256: nil, adjacentData: nil,
            environment: ["MAC32_GUEST_THREAD_STATE": "1"],
            playtest: "Finished Australia Stage 2. The split record survived a restart; the result with penalties is unverified.",
            recommendedSettings: """
                Fullscreen with Unity quality index 0 was tested on M4 in Australia Stage 2. \
                Select the resolution in the original startup window. No automatic preset is applied.
                """
        ),
    ]

    var helperID: String { "org.pipeknight.macgamecompat.steam\(steamID)" }
    var offersTessellationFix: Bool { steamID == "44350" }
}

struct LauncherError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

struct GameIdentity: Sendable {
    let app: URL
    let bundleID: String
    let version: String
    let build: String
    let executable: String
    let architectures: [String]
    let sha256: String

    static func read(_ selection: URL) throws -> Self {
        guard selection.isFileURL else {
            throw LauncherError("Choose a game installed on this Mac.")
        }
        let url = selection.standardizedFileURL
        let directory = url.deletingLastPathComponent()
        let contents = directory.deletingLastPathComponent()
        let selectedBundle = url.pathExtension.lowercased() == "app"
        guard selectedBundle || (directory.lastPathComponent == "MacOS" && contents.lastPathComponent == "Contents") else {
            throw LauncherError("Choose a Mac game’s .app or its executable inside Contents/MacOS.")
        }
        let app = (selectedBundle ? url : contents.deletingLastPathComponent()).resolvingSymlinksInPath()
        guard app.pathExtension.lowercased() == "app" else {
            throw LauncherError("The selected executable belongs to no Mac app bundle.")
        }
        let plist = app.appending(path: "Contents/Info.plist")
        let info = try PropertyListSerialization.propertyList(from: Data(contentsOf: plist), format: nil)
        guard let values = info as? [String: Any],
              let bundleID = values["CFBundleIdentifier"] as? String, !bundleID.isEmpty,
              let executable = values["CFBundleExecutable"] as? String,
              !executable.isEmpty, executable != ".", executable != "..", !executable.contains("/") else {
            throw LauncherError("The app’s Info.plist does not identify a valid main executable.")
        }
        let binary = try binaryURL(in: app, named: executable)
        guard selectedBundle || url.resolvingSymlinksInPath().path == binary.path else {
            throw LauncherError("Choose the .app or the main executable named in its Info.plist.")
        }
        return Self(
            app: app, bundleID: bundleID, version: values["CFBundleShortVersionString"] as? String ?? "Unknown",
            build: values["CFBundleVersion"] as? String ?? "Unknown", executable: executable,
            architectures: try architectures(of: binary), sha256: try hash(binary)
        )
    }

    static func binaryURL(in app: URL, named name: String) throws -> URL {
        let directory = app.appending(path: "Contents/MacOS")
        let binary = directory.appending(path: name).resolvingSymlinksInPath()
        guard binary.deletingLastPathComponent().path == directory.path,
              (try binary.resourceValues(forKeys: [.isRegularFileKey])).isRegularFile == true,
              FileManager.default.isExecutableFile(atPath: binary.path) else {
            throw LauncherError("The game’s executable is missing or outside Contents/MacOS.")
        }
        return binary
    }

    private static func architectures(of binary: URL) throws -> [String] {
        let tool = Process()
        let output = Pipe()
        tool.executableURL = URL(fileURLWithPath: "/usr/bin/lipo")
        tool.arguments = ["-archs", binary.path]
        tool.standardOutput = output
        tool.standardError = FileHandle.nullDevice
        try tool.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        tool.waitUntilExit()
        // A script or non-Mach-O can still be reported as an unsupported build.
        guard tool.terminationStatus == 0 else { return [] }
        return String(decoding: data, as: UTF8.self).split(whereSeparator: \.isWhitespace).map(String.init)
    }

    static func hash(_ binary: URL) throws -> String {
        let file = try FileHandle(forReadingFrom: binary)
        defer { try? file.close() }
        var digest = SHA256()
        while let block = try file.read(upToCount: 1024 * 1024), !block.isEmpty {
            digest.update(data: block)
        }
        return digest.finalize().map { String(format: "%02x", $0) }.joined()
    }

    func match() throws -> GameProfile {
        guard architectures.contains("i386"),
              let profile = GameProfile.supported.first(where: {
                  $0.bundleID == bundleID && $0.version == version && $0.build == build
                      && $0.executable == executable && $0.sha256 == sha256
              }) else {
            throw LauncherError("There’s no verified profile for this exact Mac build.")
        }
        if let companion = profile.companion, let expected = profile.companionSHA256 {
            let binary = try Self.binaryURL(in: app, named: companion)
            guard try Self.hash(binary) == expected else {
                throw LauncherError("The game’s second executable doesn’t match the verified Steam build.")
            }
        }
        if let data = profile.adjacentData,
           (try? app.deletingLastPathComponent().appending(path: data)
               .resourceValues(forKeys: [.isDirectoryKey]).isDirectory) != true {
            throw LauncherError("The original \(data) folder must sit next to the game’s .app. Select it in the Steam install.")
        }
        return profile
    }

    var architectureLabel: String {
        architectures.isEmpty ? "No Mach-O slices detected" : architectures.joined(separator: ", ")
    }

    static func issueURL(for identity: Self?) -> URL {
        func field(_ value: String) -> String {
            String(value.prefix(160)).components(separatedBy: .controlCharacters).joined(separator: " ")
        }
        let details = identity.map {
            """
            Mac bundle: \(field($0.bundleID))
            Version / build: \(field($0.version)) / \(field($0.build))
            Architecture: \(field($0.architectureLabel))
            Executable SHA-256: \($0.sha256)
            """
        } ?? """
            Game:
            Mac version / build:
            Storefront:
            """
        var url = URLComponents()
        url.scheme = "https"
        url.host = "github.com"
        url.path = "/PipeKnight/mac32-game-launcher/issues/new"
        url.queryItems = [
            URLQueryItem(name: "title", value: "Game compatibility request"),
            URLQueryItem(name: "body", value: "\(details)\n\nWhat happened when choosing or launching this game?\n"),
        ]
        return url.url!
    }
}
