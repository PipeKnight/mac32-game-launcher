import CoreFoundation
import CryptoKit
import Foundation
import MachO

enum GameDisplayPolicy: String, Sendable {
    case native, dirt3, grid, grid2, unity
}

enum GameRuntime: Equatable, Sendable {
    case mac32
    case nativeDataEngine
    case rosettaSteamHelper(String)
    case rosettaExecutable(adapter: String?)
    case rosettaGuest

    var requiredArchitecture: String {
        switch self {
        case .mac32, .nativeDataEngine, .rosettaGuest: "i386"
        case .rosettaSteamHelper, .rosettaExecutable: "x86_64"
        }
    }

    var launchLabel: String {
        switch self {
        case .mac32: "mac32 via Rosetta"
        case .nativeDataEngine: "Native Apple silicon"
        case .rosettaSteamHelper, .rosettaExecutable: "Rosetta"
        case .rosettaGuest: "32-bit Ports via Rosetta"
        }
    }
}

struct GameProfile: Equatable, Sendable {
    let name: String
    let steamID: String?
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
    var freshHelper = false
    var displayPolicy: GameDisplayPolicy = .native
    var isolatedSteamSaves = false
    var isolatedOfflineSaves = false
    // Older Unity players save through the signed helper's CFPreferences domain.
    var usesHelperPreferences = false
    // Some players create configuration files in the root of their own bundle.
    var needsWritableBundleRoot = false
    var experimental = false
    var runtime: GameRuntime = .mac32
    var localEdition: String? = nil
    var steamBuild: String? = nil
    // An isolated offline guest may use a single named Unix socket in its own TMPDIR.
    var privateSocketName: String? = nil

    var sessionPrefix: String { steamID ?? standaloneID }
    func localProfileDirectory(in profiles: URL? = nil) -> URL {
        let root = profiles ?? FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Application Support/Mac32 Game Launcher/Profiles", directoryHint: .isDirectory)
        return root.appending(path: sessionPrefix, directoryHint: .isDirectory)
    }

    var helperID: String { "org.pipeknight.macgamecompat.\(steamID.map { "steam\($0)" } ?? "standalone.\(standaloneID)")" }
    var editionLabel: String {
        let edition = steamID.map { "Steam \($0)" } ?? localEdition ?? "Standalone"
        let steamBuildLabel = steamBuild.map { " / \($0)" } ?? ""
        return "\(edition)\(steamBuildLabel) · Mac build \(build)"
    }

    private var standaloneID: String {
        guard let localEdition else { return bundleID }
        return "\(bundleID).\(localEdition.lowercased())"
    }
}

struct LauncherError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

struct GameEdition: Sendable {
    let name: String
    let build: String?
    let unsupportedReason: String?
    var preparation: GamePreparation? = nil
    var launchProfile: GameProfile? = nil
}

struct GamePreparation: Equatable, Sendable {
    enum InputKind: Equatable, Sendable { case unity, compatibilityLoader }

    let resourceDirectory: String
    let copyName: String
    let inputTitle: String
    let notes: String
    let download: URL
    var inputKind: InputKind = .unity
}

struct GameIdentity: Sendable {
    let app: URL
    let bundleID: String
    let version: String
    let build: String
    let executable: String
    let architectures: [String]
    let sha256: String
    let edition: GameEdition?

    static func read(_ selection: URL) throws -> Self {
        guard selection.isFileURL else {
            throw LauncherError("Choose a game installed on this Mac.")
        }
        let url = selection.standardizedFileURL
        if let identity = try GameProfileCatalog.dataGameIdentity(for: url) { return identity }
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
        let edition = GameProfileCatalog.edition(in: app, bundleID: bundleID, metadata: values)
        let bundleVersion = values["CFBundleVersion"] as? String ?? "Unknown"
        return Self(
            app: app, bundleID: bundleID, version: values["CFBundleShortVersionString"] as? String ?? bundleVersion,
            build: edition?.build ?? bundleVersion, executable: executable,
            architectures: architectures(of: binary), sha256: try hash(binary),
            edition: edition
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

    static func architectures(of binary: URL) -> [String] {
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
        if let reason = edition?.unsupportedReason {
            throw LauncherError(reason)
        }
        let candidate = edition?.launchProfile ?? GameProfileCatalog.launchable.first {
            $0.localEdition == nil && $0.bundleID == bundleID && $0.version == version && $0.build == build
        }
        guard let profile = candidate,
              profile.bundleID == bundleID, profile.version == version, profile.build == build,
              architectures.contains(profile.runtime.requiredArchitecture) else {
            throw LauncherError("There’s no launch profile for this Mac edition.")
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
        if case .rosettaSteamHelper(let name) = profile.runtime {
            let helper = try Self.binaryURL(in: app, named: name)
            guard Self.architectures(of: helper).contains(profile.runtime.requiredArchitecture) else {
                throw LauncherError("The original Steam helper needs a compatible Intel 64-bit executable.")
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
            if let edition = game.edition { fields.append("Edition: \(field(edition.name))") }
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
