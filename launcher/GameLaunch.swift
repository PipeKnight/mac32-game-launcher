import CryptoKit
import Foundation

struct GameSetting: Identifiable {
    static var windowed: Self { Self(id: "windowed", label: "Run in a window") }

    static func isWindowed(_ settings: [Self]) -> Bool {
        settings.contains { $0.id == windowed.id }
    }

    let id: String
    let label: String
    let unavailableReason: String?
    let selectedByDefault: Bool
    let environment: [String: String]
    let apply: (URL) throws -> SettingsChange?

    init(id: String, label: String, unavailableReason: String? = nil, selectedByDefault: Bool = false,
         environment: [String: String] = [:], apply: @escaping (URL) throws -> SettingsChange? = { _ in nil }) {
        self.id = id
        self.label = label
        self.unavailableReason = unavailableReason
        self.selectedByDefault = selectedByDefault
        self.environment = environment
        self.apply = apply
    }
}

struct SettingsChange {
    let file: URL
    let original: Data?
    let updated: Data

    static func restore(_ changes: [Self]) throws {
        var failure: Error?
        for change in changes.reversed() {
            // Leave changes written independently after the launcher's write.
            guard (try? Data(contentsOf: change.file)) == change.updated else { continue }
            do {
                if let original = change.original {
                    try original.write(to: change.file, options: .atomic)
                } else {
                    try FileManager.default.removeItem(at: change.file)
                }
            }
            catch { failure = error }
        }
        if let failure {
            throw LauncherError("Couldn’t restore game settings: \(failure.localizedDescription). Backups are beside the session log.")
        }
    }
}

struct PreparedGame: Sendable {
    let executable: URL
    let app: URL
    let profile: GameProfile
    let log: URL
    var rosettaAdapter: URL? = nil
    var bundledGuest: URL? = nil

    // cfprefsd can use the login account even when the launcher has a separate
    // home. Keep the helper's domain stable across launches of that same home.
    static func signedHelperID(for profile: GameProfile, freshPreferences: Bool = false) throws -> String {
        if freshPreferences || profile.freshHelper {
            return "\(profile.helperID).test\(UUID().uuidString)"
        }
        guard profile.usesHelperPreferences,
              let override = ProcessInfo.processInfo.environment["CFFIXED_USER_HOME"] else {
            return profile.helperID
        }
        let home = try canonical(FileManager.default.homeDirectoryForCurrentUser)
        guard override.hasPrefix("/"), home != "/",
              try canonical(URL(fileURLWithPath: override)) == home else {
            throw LauncherError("Couldn’t verify the alternate launcher home for game preferences.")
        }
        if try home == accountHome() { return profile.helperID }
        let suffix = SHA256.hash(data: Data(home.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
        return "\(profile.helperID).home\(suffix)"
    }

    static func prepare(
        _ selection: GameIdentity, profile: GameProfile, runtime: URL, entitlements: URL, logs: URL,
        freshPreferences: Bool = false, optionIDs: Set<String> = []
    ) throws -> Self {
        let identity = try GameIdentity.read(selection.app)
        guard try identity.match() == profile else {
            throw LauncherError("The selected game changed. Choose it again.")
        }
        let session = logs.appending(path: "\(profile.sessionPrefix)-\(UUID().uuidString)", directoryHint: .isDirectory)
        let files = FileManager.default
        try files.createDirectory(at: session, withIntermediateDirectories: true,
                                  attributes: [.posixPermissions: 0o700])
        let log = session.appending(path: "session.log")
        let output = try FileHandle(forWritingTo: log, creatingWith: "Game: \(profile.name) (\(profile.editionLabel))\n")
        defer { try? output.close() }

        if profile.runtime == .nativeDataEngine {
            let binaries = try GameProfileCatalog.nativeDataBinaries(for: profile)
            for binary in binaries {
                guard GameIdentity.architectures(of: binary).contains("arm64") else {
                    throw LauncherError("The local native engine is missing an Apple silicon component.")
                }
                try sign(["--verify", "--strict", binary.path], output: output, component: "native engine component")
            }
            guard let executable = binaries.first else { throw LauncherError("The local native engine is missing.") }
            return Self(executable: executable, app: identity.app, profile: profile, log: log)
        }
        if case .rosettaSteamHelper(let name) = profile.runtime {
            let helper = try GameIdentity.binaryURL(in: identity.app, named: name)
            try output.write(contentsOf: Data("Runtime: Rosetta with the original Steam helper\n".utf8))
            return Self(executable: helper, app: identity.app, profile: profile, log: log)
        }
        if case .rosettaExecutable(let adapterName) = profile.runtime {
            let binary = try GameIdentity.binaryURL(in: identity.app, named: identity.executable)
            let adapter = adapterName.map { runtime.deletingLastPathComponent().appending(path: $0) }
            if let adapter {
                try sign(["--verify", "--strict", adapter.path], output: output, component: "Rosetta adapter")
            }
            try output.write(contentsOf: Data("Runtime: Rosetta with isolated game data\n".utf8))
            return Self(executable: binary, app: identity.app, profile: profile, log: log, rosettaAdapter: adapter)
        }
        if profile.runtime == .rosettaGuest {
            let source = runtime.deletingLastPathComponent().appending(path: "game_loader")
            try sign(["--verify", "--strict", source.path], output: output, component: "32-bit Ports loader")
            let helper = session.appending(path: "LegacyGame.app", directoryHint: .isDirectory)
            let contents = helper.appending(path: "Contents", directoryHint: .isDirectory)
            let binaries = contents.appending(path: "MacOS", directoryHint: .isDirectory)
            try files.createDirectory(at: binaries, withIntermediateDirectories: true)
            let binary = binaries.appending(path: "game_loader")
            try files.copyItem(at: source, to: binary)
            let info: [String: Any] = ["CFBundleIdentifier": profile.helperID, "CFBundleName": profile.name,
                        "CFBundleExecutable": "game_loader", "CFBundlePackageType": "APPL",
                        "CFBundleVersion": profile.build, "NSHighResolutionCapable": false]
            let plist = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            try plist.write(to: contents.appending(path: "Info.plist"), options: .atomic)
            try sign(["--force", "--sign", "-", helper.path], output: output, component: "32-bit Ports game helper")
            try sign(["--verify", "--deep", "--strict", helper.path], output: output,
                     component: "32-bit Ports game helper")
            try output.write(contentsOf: Data("Runtime: 32-bit Ports with original Steam data\n".utf8))
            return Self(executable: binary, app: identity.app, profile: profile, log: log)
        }

        let helper = session.appending(path: "Mac32.app", directoryHint: .isDirectory)
        let resources = entitlements.deletingLastPathComponent()
        let localRuntime = try GameProfileCatalog.localMac32Runtime(for: profile, optionIDs: optionIDs, resources: resources)
        let source = localRuntime?.appending(path: "Mac32.app") ?? runtime
        let manifest = (localRuntime ?? resources).appending(path: "mac32-runtime.json")
        try sign(["--verify", "--deep", "--strict", source.path], output: output)
        try files.copyItem(at: source, to: helper)
        let payload = try RuntimePayload.verify(in: helper, manifest: manifest)
        try output.write(contentsOf: Data("mac32 runtime: \(payload.revision)\n".utf8))
        let plist = helper.appending(path: "Contents/Info.plist")
        guard var info = try PropertyListSerialization.propertyList(from: Data(contentsOf: plist), format: nil)
                as? [String: Any] else {
            throw LauncherError("The bundled mac32 helper has an invalid Info.plist.")
        }
        info["CFBundleIdentifier"] = try signedHelperID(for: profile, freshPreferences: freshPreferences)
        info["CFBundleName"] = profile.name
        info["CFBundleDisplayName"] = profile.name
        info["LSSupportsGameMode"] = true
        if GameProfileCatalog.highResolutionSurface(for: profile, optionIDs: optionIDs) {
            info["NSHighResolutionCapable"] = true
        }
        if GameProfileCatalog.readOnlyDataImage(for: profile, app: identity.app) != nil {
            info["NSRemovableVolumesUsageDescription"] = "Read the original game data from the mounted disk image."
        }
        info.removeValue(forKey: "CFBundleDocumentTypes")
        let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try data.write(to: plist, options: .atomic)

        // The copied helper’s plist now has a different signing identity. Its
        // bundled guest libraries still carry the signatures stamped at build time.
        try sign(["--force", "--sign", "-", "--options", "runtime", "--entitlements",
                  entitlements.path, helper.path], output: output)
        try sign(["--verify", "--deep", "--strict", helper.path], output: output)
        var guest: URL?
        if profile == SourceProfile.steam {
            guest = try payload.sourceEntry(in: resources)
        }
        return Self(executable: helper.appending(path: "Contents/MacOS/mac32"),
                    app: identity.app, profile: profile, log: log, bundledGuest: guest)
    }

    private static func sign(_ arguments: [String], output: FileHandle,
                             component: String = "per-game mac32 helper") throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = output
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw LauncherError("Couldn’t sign or verify the \(component). See the session log.")
        }
    }

    func start(
        settings selected: [GameSetting] = [],
        profilesDirectory: URL? = nil,
        terminated: @escaping @Sendable (String) -> Void
    ) throws -> Process {
        let (profile, settings) = try GameProfileCatalog.launchConfiguration(for: self.profile, app: app, settings: selected)
        let output = try FileHandle(forWritingTo: log)
        defer { try? output.close() }
        try output.seekToEnd()

        let process = Process()
        process.currentDirectoryURL = app.deletingLastPathComponent()
        let backupDirectory = log.deletingLastPathComponent()
        // A session log path plus a UUID can exceed Darwin's Unix socket path limit.
        let scratch = try profile.privateSocketName.map { name in
            guard profile.isolatedOfflineSaves, !profile.isolatedSteamSaves,
                  !profile.needsWritableBundleRoot, profile.runtime == .mac32 else {
                throw LauncherError("A private socket requires an isolated offline game.")
            }
            return try PrivateSocketDirectory(socket: name)
        }
        var started = false
        defer { if !started { scratch?.clean() } }
        let temporary = scratch?.url ?? backupDirectory.appending(path: "Temporary", directoryHint: .isDirectory)
        let windowed = GameSetting.isWindowed(settings)
        try output.write(contentsOf: Data("Requested display mode: \(windowed ? "windowed" : "fullscreen")\n".utf8))
        var guestExecutable: URL?
        switch profile.runtime {
        case .nativeDataEngine:
            process.executableURL = executable
            process.arguments = GameProfileCatalog.nativeDataArguments(for: profile, settings: settings)
        case .mac32:
            process.executableURL = executable
            let bundledLibraries = try GameProfileCatalog.mac32ExtraLibraryDirectories(for: profile)
            let gameLibraries = GameProfileCatalog.mac32LibraryDirectories(for: profile).map {
                app.appending(path: "Contents/\($0)")
            }
            let conditionZero = profile == ConditionZeroProfile.steam
            let original: URL
            if profile == SourceProfile.steam {
                guard let bundledGuest else { throw LauncherError("The Source entry is missing.") }
                original = bundledGuest
            } else if profile.needsWritableBundleRoot {
                guard !conditionZero, profile.isolatedSteamSaves || profile.isolatedOfflineSaves else {
                    throw LauncherError("A writable game directory needs an isolated app profile.")
                }
                original = try Self.linkedBundle(app: app, temporary: temporary)
                guestExecutable = original.appending(path: "Contents/MacOS/\(profile.executable)")
            } else {
                original = conditionZero
                    ? ConditionZeroProfile.install(for: app).appending(path: profile.executable)
                    : app
            }
            let libraryDirectories = profile == SourceProfile.steam
                ? [app.deletingLastPathComponent().deletingLastPathComponent().appending(path: "bin")]
                : (conditionZero ? [] : bundledLibraries + gameLibraries)
            let libraries = libraryDirectories.flatMap { ["-L", $0.path] }
            process.arguments = ["-v"] + libraries + [original.path] + GameProfileCatalog.mac32GuestArguments(
                for: profile, settings: settings, temporaryDirectory: temporary
            )
        case .rosettaSteamHelper:
            process.executableURL = URL(fileURLWithPath: "/usr/bin/arch")
            process.arguments = ["-x86_64", executable.path, "\(app.lastPathComponent)/Contents/MacOS/\(profile.executable)"] +
                GameProfileCatalog.rosettaArguments(for: profile, settings: settings, temporaryDirectory: temporary)
        case .rosettaExecutable:
            let adapterArguments = rosettaAdapter.map { ["/usr/bin/env", "DYLD_INSERT_LIBRARIES=\($0.path)"] } ?? []
            process.executableURL = URL(fileURLWithPath: "/usr/bin/arch")
            process.arguments = ["-x86_64"] + adapterArguments + [executable.path] +
                GameProfileCatalog.rosettaArguments(for: profile, settings: settings, temporaryDirectory: temporary)
        case .rosettaGuest:
            process.executableURL = URL(fileURLWithPath: "/usr/bin/arch")
            let image = try GameIdentity.binaryURL(in: app, named: profile.executable)
            process.arguments = ["-x86_64", executable.path, image.path]
        }
        var environment = ProcessInfo.processInfo.environment.filter {
            !$0.key.hasPrefix("MAC32_") && !$0.key.hasPrefix("LP32_")
        }
        environment.merge(profile.environment, uniquingKeysWith: { _, profile in profile })
        if let guestExecutable { environment["MAC32_EXE_AS"] = guestExecutable.path }
        for setting in settings {
            environment.merge(setting.environment, uniquingKeysWith: { _, selected in selected })
        }
        environment["MAC32_DISPLAY_MODE_POLICY"] = profile.displayPolicy.rawValue
        environment["MAC32_GAME_DISPLAY_MODE"] = windowed ? "windowed" : "fullscreen"
        GameProfileCatalog.configureDisplay(for: profile, windowed: windowed, environment: &environment)
        environment["SteamAppId"] = profile.steamID
        environment["SteamGameId"] = profile.steamID
        let image = GameProfileCatalog.readOnlyDataImage(for: profile, app: app)
        let saveLock = try profile.isolatedSteamSaves || profile.isolatedOfflineSaves || image != nil
            ? isolateSaves(for: process, profile: profile, environment: &environment,
                           profilesDirectory: profilesDirectory, temporary: temporary)
            : nil
        // A failed launch has no termination callback to release the captured lock.
        defer { if !started { try? saveLock?.close() } }
        let dataVolume = try image.map { try ReadOnlyGameData.mount($0, in: backupDirectory, log: output) }
        process.standardOutput = output
        process.standardError = output
        let log = self.log
        process.terminationHandler = { process in
            let status = process.terminationStatus
            let result: String
            if process.terminationReason == .uncaughtSignal {
                result = "The game stopped with signal \(status)."
            } else if status == 0 {
                result = "The game process exited normally."
            } else {
                result = "The game exited with status \(status)."
            }
            if let file = try? FileHandle(forWritingTo: log) {
                _ = try? file.seekToEnd()
                try? file.write(contentsOf: Data("\n\(result)\n".utf8))
                dataVolume?.detach(log: file)
                try? file.close()
            } else {
                dataVolume?.detach(log: .nullDevice)
            }
            try? saveLock?.close()
            scratch?.clean()
            terminated(result)
        }

        var changes: [SettingsChange] = []
        do {
            if let dataVolume {
                try GameProfileCatalog.setDataVolume(for: profile, at: dataVolume.url, environment: &environment)
                process.currentDirectoryURL = dataVolume.url
            }
            if saveLock != nil, let home = environment["CFFIXED_USER_HOME"],
               let change = try GameProfileCatalog.prepareIsolatedLaunch(
                for: profile, app: app, home: URL(fileURLWithPath: home), settings: settings,
                environment: &environment, backupDirectory: backupDirectory) {
                changes.append(change)
            }
            if profile.runtime == .nativeDataEngine, let home = environment["CFFIXED_USER_HOME"] {
                try GameProfileCatalog.configureNativeDataLaunch(
                    for: profile, app: app, home: URL(fileURLWithPath: home),
                    process: process, environment: &environment
                )
            }
            if profile == ConditionZeroProfile.steam, let home = environment["CFFIXED_USER_HOME"] {
                try ConditionZeroProfile.configure(marker: app, home: URL(fileURLWithPath: home),
                                                   process: process, environment: &environment)
            }
            if profile == SourceProfile.steam {
                guard saveLock != nil, let home = environment["CFFIXED_USER_HOME"] else {
                    throw LauncherError("Source needs an isolated profile.")
                }
                try SourceProfile.configure(marker: app, home: URL(fileURLWithPath: home),
                                            process: process, environment: &environment)
            }
            if let change = try GameProfileCatalog.prepareLaunch(for: profile, backupDirectory: backupDirectory) {
                changes.append(change)
            }
            for setting in settings {
                if let reason = setting.unavailableReason { throw LauncherError(reason) }
                if let change = try setting.apply(backupDirectory) {
                    changes.append(change)
                }
            }
            process.environment = environment
            try process.run()
            started = true
        } catch {
            dataVolume?.detach(log: output)
            try SettingsChange.restore(changes)
            throw error
        }
        return process
    }

    // Keep Contents itself local: resolving Contents/.. through a single
    // symlink would send configuration writes back to the installation.
    static func linkedBundle(app: URL, temporary: URL) throws -> URL {
        let files = FileManager.default
        let bundle = temporary.appending(path: app.lastPathComponent, directoryHint: .isDirectory)
        let source = app.appending(path: "Contents", directoryHint: .isDirectory)
        let contents = bundle.appending(path: "Contents", directoryHint: .isDirectory)
        let attributes: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
        // A prepared launch has its own new session. Refuse any pre-existing
        // temporary directory (including links left by a previous process).
        try files.createDirectory(at: temporary, withIntermediateDirectories: false, attributes: attributes)
        try files.createDirectory(at: bundle, withIntermediateDirectories: false, attributes: attributes)
        try files.createDirectory(at: contents, withIntermediateDirectories: false, attributes: attributes)
        for item in try files.contentsOfDirectory(at: source, includingPropertiesForKeys: nil) {
            try files.createSymbolicLink(at: contents.appending(path: item.lastPathComponent),
                                         withDestinationURL: item)
        }
        return bundle
    }

    private func isolateSaves(
        for process: Process, profile: GameProfile, environment: inout [String: String], profilesDirectory: URL?, temporary: URL
    ) throws -> FileHandle {
        let files = FileManager.default
        let localDirt = profile.isolatedSteamSaves && profile.displayPolicy == .dirt3
        // Keep the login account's Steam client and protected directories even in an alternate launcher home.
        let userHome = localDirt ? URL(fileURLWithPath: try Self.accountHome()) : files.homeDirectoryForCurrentUser
        var root = profile.localProfileDirectory(in: profilesDirectory)
        // Foundation can spell the Darwin temporary home as /var/... even
        // when CFFIXED_USER_HOME was canonical. Resolve just that system alias.
        if profile.privateSocketName != nil, profilesDirectory == nil, userHome.path.hasPrefix("/var/") {
            guard try Self.canonical(userHome) == "/private" + userHome.path else {
                throw LauncherError("The offline game’s home contains an unexpected link.")
            }
            root = URL(fileURLWithPath: "/private" + root.path, isDirectory: true)
        }
        let home = root.appending(path: "Home", directoryHint: .isDirectory)
        let saves = root.appending(path: "Saves", directoryHint: .isDirectory)
        let steam = home.appending(path: "Library/Application Support/Steam", directoryHint: .isDirectory)
        let requiredDirectories = [temporary, home.appending(path: "Library/Preferences")]
        let steamDirectories = profile.isolatedSteamSaves ? [saves, steam] : []
        if profile.privateSocketName != nil || localDirt {
            // Refuse existing redirects before creating any directories in the persistent profile.
            var ancestor = root
            var entry = stat()
            while lstat(ancestor.path, &entry) != 0 {
                guard errno == ENOENT, ancestor.path != "/" else {
                    throw LauncherError("Couldn’t inspect the local profile directory.")
                }
                ancestor.deleteLastPathComponent()
            }
            guard entry.st_mode & S_IFMT == S_IFDIR, try Self.canonical(ancestor) == ancestor.path else {
                throw LauncherError("The local profile directory contains a link.")
            }
            let paths = [root, home, home.appending(path: "Library"), home.appending(path: "Library/Preferences")]
            let extra = localDirt ? [saves, steam.deletingLastPathComponent(), steam, home.appending(path: "local")] : []
            for path in paths + extra {
                var info = stat()
                if lstat(path.path, &info) == 0 {
                    guard info.st_mode & S_IFMT == S_IFDIR, info.st_uid == geteuid(),
                          try Self.canonical(path) == path.path,
                          !localDirt || ![root, home, saves].contains(path) || info.st_mode & 0o777 == 0o700 else {
                        throw LauncherError("The profile must be a private local directory without links.")
                    }
                } else if errno != ENOENT { throw LauncherError("Couldn’t inspect the local profile.") }
            }
        }
        for directory in requiredDirectories + steamDirectories {
            try files.createDirectory(at: directory, withIntermediateDirectories: true,
                                      attributes: [.posixPermissions: 0o700])
        }

        let lockPath = root.appending(path: ".session-lock").path
        let descriptor = open(lockPath, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard descriptor >= 0 else { throw LauncherError("Couldn’t open the local save lock.") }
        let lock = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            throw LauncherError("The local save profile is already in use.")
        }

        let client = userHome.appending(path: "Library/Application Support/Steam/Steam.AppBundle")
        if profile.isolatedSteamSaves {
            let link = steam.appending(path: "Steam.AppBundle")
            if (try? files.destinationOfSymbolicLink(atPath: link.path)) != client.path {
                try files.createSymbolicLink(at: link, withDestinationURL: client)
            }
            environment["MAC32_LOCAL_STEAM_SAVES"] = saves.path
        }

        environment["HOME"] = home.path
        environment["CFFIXED_USER_HOME"] = home.path
        environment["TMPDIR"] = temporary.path
        if let socket = profile.privateSocketName {
            try isolateOfflineGuest(process, home: home, temporary: temporary, socket: socket, environment: &environment)
            return lock
        }
        let network: String
        if profile == SourceProfile.steam {
            network = """
                (deny network*)
                (allow network-outbound (remote tcp "localhost:*") (remote udp "localhost:*"))
                """
        } else if profile == ConditionZeroProfile.steam || profile == ASAMUProfile.steam {
            network = """
                (deny network*)
                (allow network-outbound (remote ip "localhost:*"))
                (allow network-inbound (local udp "localhost:*") (local tcp "localhost:*"))
                (allow network-bind (local udp "localhost:*") (local tcp "localhost:*"))
                """
        } else if profile.isolatedOfflineSaves {
            network = #"""
                (deny network*)
                (deny mach-lookup (global-name-regex #"[sS][tT][eE][aA][mM]"))
                """#
        } else if profile.isolatedSteamSaves {
            network = """
            (deny network-outbound (remote ip "*:*"))
            (allow network-outbound (remote ip "localhost:*"))
            """
        } else {
            network = """
            (deny network*)
            (allow network-bind (local tcp "localhost:*"))
            (allow network-inbound (local tcp "localhost:*"))
            """
        }
        // These Steam games may try to relaunch the unwrapped game on connection failure.
        let isolatedRelaunch = [
            PixelHeroesProfile.steam, ConditionZeroProfile.steam, SourceProfile.steam, TitanSoulsProfile.steam,
            ASAMUProfile.steam, PikunikuProfile.steam, GreatPerhapsProfile.steam, BlackBookProfile.steam,
            BabaIsYouProfile.steam, BlasphemousProfile.steam,
            BotaniculaProfile.steam, ChildrenOfMortaProfile.steam, DeusExHRProfile.steam, FranBowProfile.steam,
        ].contains(profile)
        // Keep Steam games that persist Unity preferences in the helper inside that domain.
        let helperPreferences = profile.isolatedSteamSaves && profile.usesHelperPreferences
        let relaunch = isolatedRelaunch || profile.needsWritableBundleRoot || helperPreferences || localDirt
            ? #"(deny process-exec (literal "/usr/bin/open"))"# : ""
        let preferences = profile.usesHelperPreferences ? "" :
            #"(deny mach-lookup (global-name "com.apple.cfprefsd.agent") (global-name "com.apple.cfprefsd.daemon"))"#
        let support = userHome.appending(path: "Library/Application Support")
        let original: URL?
        if profile == DeusExHRProfile.steam || localDirt {
            original = support.appending(path: "Feral Interactive")
        } else if profile == FranBowProfile.steam {
            original = support.appending(path: profile.bundleID)
        } else {
            original = nil
        }
        let originalSettings = original == nil ? "" : #"(deny file-read* (subpath (param "ORIGINAL_SETTINGS")))"#
        let sandbox = """
            (version 1) (allow default) (deny file-write*)
             (allow file-write* (subpath (param "PROFILE")) (subpath (param "TEMP")) (literal "/dev/null"))
             (deny file-write* (subpath (param "INSTALL")))
             (deny file-read* (subpath (param "STEAM_USERDATA")))
             \(originalSettings)
             \(preferences)
             \(network)
             \(relaunch)
            """
        // Darwin tmpnam in this runtime uses a short pathname under /tmp.
        // exec preserves the shell PID, so only this game's generated names are writable.
        let launch = #"""
            policy=$1
            shift
            tmpnam=$(printf '(allow file-write* (regex #"^/private/tmp/mac32[.]%s[.][0-9]+$"))' "$$")
            exec /usr/bin/sandbox-exec -p "$policy
            $tmpnam" "$@"
            """#
        guard let command = process.executableURL else { throw LauncherError("The game command is missing.") }
        // Seatbelt matches the kernel path. Foundation can shorten /private/var
        // to /var even after resolving symlinks, which denies writes to test profiles.
        func sandboxPath(_ directory: URL) throws -> String {
            guard let path = realpath(directory.path, nil) else {
                throw LauncherError("Couldn’t resolve a directory for the local save sandbox.")
            }
            defer { free(path) }
            return String(cString: path)
        }
        let steamUserdata = client.deletingLastPathComponent().appending(path: "userdata")
        let steamUserdataPath = files.fileExists(atPath: steamUserdata.path)
            ? try sandboxPath(steamUserdata)
            : steamUserdata.path
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        let install = profile == SourceProfile.steam
            ? app.deletingLastPathComponent().deletingLastPathComponent() : app.deletingLastPathComponent()
        var parameters = ["-c", launch, "mac32-local-saves", sandbox,
                              "-D", "PROFILE=\(try sandboxPath(root))",
                              "-D", "TEMP=\(try sandboxPath(temporary))",
                              "-D", "INSTALL=\(try sandboxPath(install))",
                              "-D", "STEAM_USERDATA=\(steamUserdataPath)"]
        if let original {
            let path = files.fileExists(atPath: original.path)
                ? try sandboxPath(original) : original.resolvingSymlinksInPath().path
            parameters += ["-D", "ORIGINAL_SETTINGS=\(path)"]
        }
        process.arguments = parameters + [command.path] + (process.arguments ?? [])
        return lock
    }

    // URL.resolvingSymlinksInPath can shorten /private/var back to /var.
    // Use the same spelling as the Darwin socket and sandbox APIs.
    private static func canonical(_ url: URL) throws -> String {
        guard let p = realpath(url.path, nil) else { throw LauncherError("Couldn’t resolve a game path.") }
        defer { free(p) }
        return String(cString: p)
    }

    private static func accountHome() throws -> String {
        var entry = passwd()
        var result: UnsafeMutablePointer<passwd>?
        var buffer = [CChar](repeating: 0, count: max(16_384, sysconf(_SC_GETPW_R_SIZE_MAX)))
        return try buffer.withUnsafeMutableBufferPointer { bytes -> String in
            guard getpwuid_r(geteuid(), &entry, bytes.baseAddress, bytes.count, &result) == 0,
                  result != nil, let directory = entry.pw_dir, directory.pointee == 47 else {
                throw LauncherError("Couldn’t resolve the account home directory.")
            }
            return try canonical(URL(fileURLWithPath: String(cString: directory)))
        }
    }

    private func isolateOfflineGuest(_ process: Process, home: URL, temporary: URL,
                                     socket: String, environment: inout [String: String]) throws {
        guard let command = process.executableURL else {
            throw LauncherError("Couldn’t resolve the offline game’s launch paths.")
        }
        // Foundation can follow CFFIXED_USER_HOME. Protect the login home too,
        // independently of the environment inherited by the launcher.
        let user = try Self.canonical(FileManager.default.homeDirectoryForCurrentUser)
        let account = try Self.accountHome()
        let local = try Self.canonical(home)
        let tmp = try Self.canonical(temporary)
        let game = try Self.canonical(app)
        let runtime = try Self.canonical(command.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent())
        let executable = try Self.canonical(command)
        guard user != "/", account != "/", runtime != "/", game != "/",
              local == home.path, tmp == temporary.path, executable.hasPrefix(runtime + "/"),
              local != user, !user.hasPrefix(local + "/"), local != account, !account.hasPrefix(local + "/"),
              game != local, !game.hasPrefix(local + "/"), !local.hasPrefix(game + "/") else {
            throw LauncherError("The offline game’s paths overlap or contain links.")
        }
        environment = environment.filter { key, _ in
            ["HOME", "CFFIXED_USER_HOME", "SteamAppId", "SteamGameId", "MAC32_DISPLAY_MODE_POLICY",
             "MAC32_GAME_DISPLAY_MODE"].contains(key) || profile.environment[key] != nil
        }
        environment["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin"
        environment["TMPDIR"] = tmp
        var parameters = ["-D", "PRIVATE=\(user)", "-D", "LOCAL=\(local)", "-D", "TEMP=\(tmp)",
                          "-D", "GAME=\(game)", "-D", "RUNTIME=\(runtime)", "-D", "EXEC=\(executable)",
                          "-D", "ENDPOINT=\(tmp)/\(socket)", "-D", "ACCOUNT=\(account)"]
        // realpath needs metadata on ancestors, even where reading files is denied.
        var parents = Set<String>()
        for path in [local, game, runtime, tmp] {
            var parent = (path as NSString).deletingLastPathComponent
            while parent == user || parent.hasPrefix(user + "/") || parent == account || parent.hasPrefix(account + "/") {
                parents.insert(parent)
                parent = (parent as NSString).deletingLastPathComponent
            }
        }
        var policy = #"""
            (version 1) (allow default)
            (deny file-read* (subpath (param "PRIVATE")) (subpath (param "ACCOUNT")))
            (allow file-read* (subpath (param "GAME")) (subpath (param "RUNTIME"))
                (subpath (param "LOCAL")) (subpath (param "TEMP")))
            (deny file-write*)
            (allow file-write* (subpath (param "LOCAL")) (subpath (param "TEMP")) (literal "/dev/null"))
            (deny file-write* (subpath (param "GAME")) (subpath (param "RUNTIME")))
            (deny mach-lookup (global-name "com.apple.cfprefsd.agent") (global-name "com.apple.cfprefsd.daemon")
                (global-name-regex #"[sS][tT][eE][aA][mM]"))
            (deny process-exec) (allow process-exec (literal (param "EXEC")))
            (deny process-fork) (deny signal (target others))
            (deny network*)
            (allow network-bind (local unix-socket (literal (param "ENDPOINT"))))
            (allow network-inbound (local unix-socket (literal (param "ENDPOINT"))))
            (allow network-outbound (remote unix-socket (literal (param "ENDPOINT"))))
            """#
        for (index, path) in parents.sorted().enumerated() {
            parameters += ["-D", "P\(index)=\(path)"]
            policy += "\n(allow file-read-metadata (literal (param \"P\(index)\")))"
        }
        process.executableURL = URL(fileURLWithPath: "/usr/bin/sandbox-exec")
        process.arguments = parameters + ["-p", policy, executable] + (process.arguments ?? [])
    }
}

// Never reuse a previous socket or leave unpacked data in Logs.
private struct PrivateSocketDirectory: Sendable {
    let url: URL
    private let device: dev_t
    private let inode: ino_t

    init(socket: String) throws {
        let error = LauncherError("Couldn’t create a short, private temporary directory for the game.")
        var path = [CChar](repeating: 0, count: Int(PATH_MAX))
        let length = confstr(_CS_DARWIN_USER_TEMP_DIR, &path, path.count)
        guard length > 1, length <= path.count, let base = realpath(path, nil) else { throw error }
        defer { free(base) }
        var template = (String(cString: base) + "/mac32.XXXXXX").utf8CString
        guard !socket.isEmpty, socket.utf8.allSatisfy({ (97...122).contains($0) }),
              template.count + 1 + socket.utf8.count <= MemoryLayout.size(ofValue: sockaddr_un().sun_path),
              let name = template.withUnsafeMutableBufferPointer({ buffer in
                  mkdtemp(buffer.baseAddress!).map { String(cString: $0) }
              }) else { throw error }
        var info = stat()
        guard lstat(name, &info) == 0, info.st_uid == geteuid(),
              info.st_mode & S_IFMT == S_IFDIR, info.st_mode & 0o777 == 0o700 else {
            rmdir(name)
            throw error
        }
        url = URL(fileURLWithPath: name, isDirectory: true)
        device = info.st_dev
        inode = info.st_ino
    }

    func clean() {
        var info = stat()
        guard lstat(url.path, &info) == 0, info.st_dev == device, info.st_ino == inode,
              info.st_uid == geteuid(), info.st_mode & S_IFMT == S_IFDIR else { return }
        try? FileManager.default.removeItem(at: url)
    }
}

private struct ReadOnlyGameData: Sendable {
    let url: URL
    private let ownedDevice: String?

    static func mount(_ image: URL, in directory: URL, log: FileHandle) throws -> Self {
        let name = image.deletingPathExtension().lastPathComponent
        func existingMount() throws -> URL? {
            let info = try diskImageCommand(["info", "-plist"], log: log)
            let entries = info?["images"] as? [[String: Any]] ?? []
            for entry in entries where (entry["writeable"] as? Bool) == false {
                guard let path = entry["image-path"] as? String,
                      URL(fileURLWithPath: path).resolvingSymlinksInPath().path == image.path else { continue }
                for entity in entry["system-entities"] as? [[String: Any]] ?? [] {
                    if let path = entity["mount-point"] as? String,
                       let mount = readOnlyVolume(at: path), mount.lastPathComponent == name {
                        return mount
                    }
                }
            }
            return nil
        }

        if let found = try existingMount() {
            try log.write(contentsOf: Data("Using the original read-only game data volume.\n".utf8))
            return Self(url: found, ownedDevice: nil)
        }
        let target = directory.appending(path: name, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: false)
        let result = try diskImageCommand(["attach", "-readonly", "-nobrowse", "-owners", "off",
                                          "-mountpoint", target.path, "-plist", image.path], log: log)
        let entities = result?["system-entities"] as? [[String: Any]] ?? []
        if let mount = readOnlyVolume(at: target.path),
           let match = entities.first(where: { entity in
               guard let path = entity["mount-point"] as? String else { return false }
               return readOnlyVolume(at: path) == mount
           }), let device = match["dev-entry"] as? String {
            try? log.write(contentsOf: Data("Mounted the original game data read-only for this session.\n".utf8))
            return Self(url: mount, ownedDevice: device)
        }
        // Another launcher may have mounted this image while attach was starting.
        if let found = try existingMount() { return Self(url: found, ownedDevice: nil) }
        throw LauncherError("Couldn’t mount the original game data read-only. See the session log.")
    }

    func detach(log: FileHandle) {
        guard let ownedDevice, let fs = Self.fileSystem(at: url.path),
              fs.device == ownedDevice, fs.mountPoint == url.path else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        process.arguments = ["detach", url.path]
        process.standardOutput = log
        process.standardError = log
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            try? log.write(contentsOf: Data("Couldn’t detach the game data volume.\n".utf8))
        }
    }

    private static func readOnlyVolume(at path: String) -> URL? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        let canonicalPath = String(cString: resolved)
        guard let fs = fileSystem(at: canonicalPath), fs.readOnly, fs.mountPoint == canonicalPath else { return nil }
        return URL(fileURLWithPath: canonicalPath, isDirectory: true)
    }

    private static func fileSystem(at path: String) -> (mountPoint: String, device: String, readOnly: Bool)? {
        var info = statfs()
        guard statfs(path, &info) == 0 else { return nil }
        let mount = withUnsafeBytes(of: &info.f_mntonname) {
            String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
        }
        let device = withUnsafeBytes(of: &info.f_mntfromname) {
            String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
        }
        return (mount, device, info.f_flags & UInt32(MNT_RDONLY) != 0)
    }

    private static func diskImageCommand(_ arguments: [String], log: FileHandle) throws -> [String: Any]? {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = log
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
    }
}

extension GamePreparation {
    func prepare(selection: GameIdentity, input: URL?, destination: URL, resources: URL, log: URL) throws -> URL {
        let identity = try GameIdentity.read(selection.app)
        guard identity.edition?.preparation == self, identity.sha256 == selection.sha256 else {
            throw LauncherError("The selected game changed. Choose it again.")
        }
        let source: URL
        switch inputKind {
        case .unity:
            guard let input else { throw LauncherError("Choose the matching Unity installer or player.") }
            source = input
        case .compatibilityLoader:
            source = resources.deletingLastPathComponent().appending(path: "Helpers/game_loader")
            guard FileManager.default.isExecutableFile(atPath: source.path) else {
                throw LauncherError("The 32-bit Ports loader is missing from this copy of the launcher.")
            }
        }
        let output = destination.appending(path: copyName, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: log.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let logFile = try FileHandle(forWritingTo: log, creatingWith: "Preparing \(identity.edition?.name ?? copyName)\n")
        defer { try? logFile.close() }

        let script = resources.appending(path: "\(resourceDirectory)/patch.sh")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [script.path, identity.app.path, source.path, destination.path]
        process.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
        process.standardOutput = logFile
        process.standardError = logFile
        try process.run()
        process.waitUntilExit()
        guard process.terminationReason == .exit, process.terminationStatus == 0 else {
            throw LauncherError("Couldn’t prepare the game copy. See Show Logs for details.")
        }
        return output
    }
}

private extension FileHandle {
    convenience init(forWritingTo url: URL, creatingWith header: String) throws {
        try Data(header.utf8).write(to: url, options: .withoutOverwriting)
        try self.init(forWritingTo: url)
        try seekToEnd()
    }
}
