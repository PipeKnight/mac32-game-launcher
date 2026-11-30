import CoreFoundation
import CryptoKit
import Foundation
import MachO

struct GameProfile: Equatable, Sendable {
    let name: String
    let steamID: String
    let bundleID: String
    let version: String
    let build: String
    let executable: String
    let requiredSHA256: String?
    let companion: String?
    let adjacentData: String?
    let environment: [String: String]
    let playtest: String
    let recommendedSettings: String

    static let supported: [Self] = [
        .init(
            name: "GRID 2", steamID: "44350", bundleID: "com.feralinteractive.grid2reloaded",
            version: "1.0", build: "60249.16319", executable: "Grid 2",
            requiredSHA256: "f7f456ce5ed7060e00be071d731301e383619edf34a106dc220cdcb0c806d808",
            companion: nil, adjacentData: "Grid2Data",
            environment: ["MAC32_NATIVE_CARBON_QUEUE": "1", "MAC32_GRID2_COMPAT_STARTUP": "1"],
            playtest: "Completed an offline event and reloaded the Steam profile.",
            recommendedSettings: """
                On a 1512 × 982 desktop, use the fullscreen Retina preset: Low quality, \
                2× MSAA, and Cloth and Water on Low. You can also disable tessellation \
                in the existing graphics file without changing the resolution.
                """
        ),
        .init(
            name: "Borderlands: The Pre-Sequel", steamID: "261640",
            bundleID: "com.aspyr.borderlandspresequel.steam",
            version: "1.0.7", build: "133511", executable: "BorderlandsPreSequel",
            requiredSHA256: nil,
            companion: "BorderlandsPreSequelsub",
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
            requiredSHA256: "98eb0f3ede950c55076e407b31d169df41bc52c2eceb616ddcae76d68dc245f1",
            companion: nil, adjacentData: nil,
            environment: ["MAC32_GUEST_THREAD_STATE": "1"],
            playtest: "Finished Australia Stage 1 offline and reloaded the championship standings and time.",
            recommendedSettings: """
                Fullscreen with Unity quality index 0 was tested on M4 in Australia Stage 2. \
                Select the resolution in the original startup window. No automatic preset is applied.
                """
        ),
    ]

    var helperID: String { "org.pipeknight.macgamecompat.steam\(steamID)" }
    var editionLabel: String { "Steam \(steamID) · Mac build \(build)" }
    var offersTessellationFix: Bool { steamID == "44350" }
}

struct LauncherError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

enum OriginalGridEdition: String, Sendable {
    case retail = "GRID · Retail disk-image edition"
    case extracted = "GRID · Extracted-data edition"
    case unknown = "GRID · Unrecognized data layout"

    static func detect(in app: URL, metadata: [String: Any]) -> Self {
        let files = FileManager.default
        let resources = app.appending(path: "Contents/Resources")
        guard files.isReadableFile(atPath: resources.appending(path: "GRID.rsrc").path),
              let entries = try? files.contentsOfDirectory(
                  at: resources, includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey],
                  options: [.skipsHiddenFiles]
              ) else { return .unknown }
        let data = entries.contains { entry in
            (try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true &&
                ["audio", "cars", "tracks"].allSatisfy { name in
                    let directory = entry.appending(path: name)
                    return (try? directory.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
                }
        }
        let diskImage = entries.contains(where: isDiskImage)
        let versionType = metadata["FeralVersionType"] as? String ??
            (metadata["FeralVersionType"] as? NSNumber)?.stringValue
        switch versionType {
        case "0" where diskImage: return .retail
        case "1" where data: return .extracted
        case nil where diskImage && !data: return .retail
        case nil where data && !diskImage: return .extracted
        default: return .unknown
        }
    }

    private static func isDiskImage(_ file: URL) -> Bool {
        guard file.pathExtension.lowercased() == "dmg",
              let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              values.isRegularFile == true, let size = values.fileSize, size >= 512,
              let handle = try? FileHandle(forReadingFrom: file) else { return false }
        defer { try? handle.close() }
        do {
            try handle.seek(toOffset: UInt64(size - 512))
            return try handle.read(upToCount: 4) == Data("koly".utf8)
        } catch {
            return false
        }
    }

    var launchStatus: String {
        switch self {
        case .retail: "No verified launch path for this retail edition. The original DVD check and online activation have not succeeded."
        case .extracted: "This edition has completed an offline race in the compatibility runtime. Its launch profile is still being qualified for this app."
        case .unknown: "The original GRID was detected, but its game data or edition metadata could not be identified."
        }
    }
}

struct GameIdentity: Sendable {
    let app: URL
    let bundleID: String
    let version: String
    let build: String
    let executable: String
    let architectures: [String]
    let sha256: String
    let originalGridEdition: OriginalGridEdition?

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
        let grid = bundleID == "com.feralinteractive.grid.gr"
        let build = grid ? gridBuild(in: app) : nil
        return Self(
            app: app, bundleID: bundleID, version: values["CFBundleShortVersionString"] as? String ?? "Unknown",
            build: build ?? (values["CFBundleVersion"] as? String) ?? "Unknown", executable: executable,
            architectures: architectures(of: binary), sha256: try hash(binary),
            originalGridEdition: grid ? OriginalGridEdition.detect(in: app, metadata: values) : nil
        )
    }

    private static func gridBuild(in app: URL) -> String? {
        let file = app.appending(path: "Contents/Resources/BuildTag.txt")
        guard let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 64),
              let line = String(data: data, encoding: .utf8)?.split(whereSeparator: \.isNewline).first,
              !line.isEmpty, line.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
        return String(line)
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

    private static func architectures(of binary: URL) -> [String] {
        let types = CFBundleCopyExecutableArchitecturesForURL(binary as CFURL) as? [NSNumber] ?? []
        return types.map { type in
            switch type.int32Value {
            case CPU_TYPE_I386: "i386"
            case CPU_TYPE_X86_64: "x86_64"
            case CPU_TYPE_ARM64: "arm64"
            case CPU_TYPE_ARM: "arm"
            case CPU_TYPE_POWERPC: "ppc"
            case CPU_TYPE_POWERPC64: "ppc64"
            default: "CPU 0x\(String(type.uint32Value, radix: 16))"
            }
        }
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
        if let originalGridEdition {
            throw LauncherError(originalGridEdition.launchStatus)
        }
        guard architectures.contains("i386"),
              let profile = GameProfile.supported.first(where: {
                  $0.bundleID == bundleID && $0.version == version && $0.build == build
              }) else {
            throw LauncherError("There’s no verified profile for this Mac edition.")
        }
        if let requiredSHA256 = profile.requiredSHA256,
           requiredSHA256 != sha256 || profile.executable != executable {
            throw LauncherError("This edition needs a compatibility patch that has only been verified for a different executable build.")
        }
        if let companion = profile.companion {
            let binary = try Self.binaryURL(in: app, named: companion)
            let steamLibrary = binary.deletingLastPathComponent().appending(path: "libsteam_api.dylib")
            guard Self.architectures(of: binary).contains("i386"),
                  Self.architectures(of: steamLibrary).contains("i386") else {
                throw LauncherError("This Steam edition needs an i386 game executable and Steam library.")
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
        let details = identity.map { game in
            var fields = ["Mac bundle: \(field(game.bundleID))"]
            if let edition = game.originalGridEdition { fields.append("Edition: \(edition.rawValue)") }
            fields.append(contentsOf: [
                "Version / build: \(field(game.version)) / \(field(game.build))",
                "Architecture: \(field(game.architectureLabel))",
                "Executable SHA-256: \(game.sha256)",
            ])
            return fields.joined(separator: "\n")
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
