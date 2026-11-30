import Foundation

struct PreparedGame: Sendable {
    let executable: URL
    let app: URL
    let profile: GameProfile
    let log: URL

    static func prepare(
        _ selection: GameIdentity, profile: GameProfile, runtime: URL, entitlements: URL, logs: URL,
        freshPreferences: Bool = false
    ) throws -> Self {
        let identity = try GameIdentity.read(selection.app)
        guard try identity.match() == profile else {
            throw LauncherError("The selected game changed. Choose it again.")
        }
        let session = logs.appending(path: "\(profile.steamID)-\(UUID().uuidString)", directoryHint: .isDirectory)
        let files = FileManager.default
        try files.createDirectory(at: session, withIntermediateDirectories: true,
                                  attributes: [.posixPermissions: 0o700])
        let log = session.appending(path: "session.log")
        let output = try FileHandle(forWritingTo: log, creatingWith: "Game: \(profile.name) (Steam \(profile.steamID))\n")
        defer { try? output.close() }

        let helper = session.appending(path: "Mac32.app", directoryHint: .isDirectory)
        try files.copyItem(at: runtime, to: helper)
        let plist = helper.appending(path: "Contents/Info.plist")
        guard var info = try PropertyListSerialization.propertyList(from: Data(contentsOf: plist), format: nil)
                as? [String: Any] else {
            throw LauncherError("The bundled mac32 helper has an invalid Info.plist.")
        }
        info["CFBundleIdentifier"] = freshPreferences
            ? "\(profile.helperID).test\(UUID().uuidString)"
            : profile.helperID
        info["CFBundleName"] = profile.name
        info["CFBundleDisplayName"] = profile.name
        info.removeValue(forKey: "CFBundleDocumentTypes")
        let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try data.write(to: plist, options: .atomic)

        // The copied helper’s plist now has a different signing identity. Its
        // bundled guest libraries still carry the signatures stamped at build time.
        try sign(["--force", "--sign", "-", "--options", "runtime", "--entitlements",
                  entitlements.path, helper.path], output: output)
        try sign(["--verify", "--deep", "--strict", helper.path], output: output)
        return Self(executable: helper.appending(path: "Contents/MacOS/mac32"),
                    app: identity.app, profile: profile, log: log)
    }

    private static func sign(_ arguments: [String], output: FileHandle) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = output
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw LauncherError("Couldn’t sign or verify the per-game mac32 helper. See the session log.")
        }
    }

    func start(
        settingsFile: URL?, recommendedGridPreferences: URL? = nil,
        terminated: @escaping @Sendable (String) -> Void
    ) throws -> Process {
        let output = try FileHandle(forWritingTo: log)
        defer { try? output.close() }
        try output.seekToEnd()

        let process = Process()
        process.executableURL = executable
        process.currentDirectoryURL = app.deletingLastPathComponent()
        let libraries = ["Frameworks", "Resources", "MacOS"].flatMap {
            ["-L", app.appending(path: "Contents/\($0)").path]
        }
        process.arguments = ["-v"] + libraries + [app.path]
        var environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("MAC32_") }
        environment.merge(profile.environment, uniquingKeysWith: { _, profile in profile })
        environment["SteamAppId"] = profile.steamID
        environment["SteamGameId"] = profile.steamID
        process.environment = environment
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
                try? file.close()
            }
            terminated(result)
        }

        let backupDirectory = log.deletingLastPathComponent()
        var changes: [GridSettings.Change] = []
        do {
            if let settingsFile,
               let change = try GridSettings.disableTessellation(in: settingsFile, backupDirectory: backupDirectory) {
                changes.append(change)
            }
            if let recommendedGridPreferences,
               let change = try GridSettings.applyRecommendation(in: recommendedGridPreferences, backupDirectory: backupDirectory) {
                changes.append(change)
            }
            try process.run()
        } catch {
            try GridSettings.restore(changes)
            throw error
        }
        return process
    }
}

enum GridSettings {
    struct Change {
        let file: URL
        let original: Data
        let updated: Data
    }

    private static var directory: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(
            path: "Library/Application Support/Feral Interactive/Grid 2"
        )
    }

    static var file: URL { directory.appending(path: "HardwareSettings/hardware_settings_config.xml") }
    static var preferences: URL { directory.appending(path: "Preferences Data") }
    static let recommendedWidth = 1512
    static let recommendedHeight = 982

    private static let lowQuality = [
        "AdvancedFog": "off", "AmbientOcclusion": "low", "Anisotropic": "off",
        "Cloth": "low", "Crowd": "low", "GroundCover": "low", "NightLighting": "low",
        "Objects": "medium", "Particles": "low", "PostProcess": "low", "Shadows": "low",
        "Skidmarks": "off", "Trees": "medium", "VehicleReflections": "low", "Vehicles": "low", "Water": "low",
    ]

    static func applyRecommendation(in file: URL, backupDirectory: URL) throws -> Change? {
        let (original, xml) = try read(file)
        guard let root = xml.rootElement(), root.name == "registry",
              let setup = registryKey(["HKEY_CURRENT_USER", "Software", "Feral Interactive", "Grid 2", "Setup"], in: root),
              let direct3D = registryKey(["HKEY_CURRENT_USER", "Software", "IndirectX", "Direct3D", "Config"], in: root) else {
            throw LauncherError("Unrecognized GRID 2 Preferences Data. Use the game’s graphics menu.")
        }
        let qualityChanged = try apply(lowQuality, ofType: "string", to: setup)
        let displayChanged = try apply(["ScreenW": String(recommendedWidth), "ScreenH": String(recommendedHeight), "FullScreen": "1"],
                                       ofType: "integer", to: setup)
        let aaChanged = try apply(["FSAALevel": "2"], ofType: "integer", to: direct3D)
        guard qualityChanged || displayChanged || aaChanged else { return nil }
        return try write(xml, original: original, file: file,
                         backup: backupDirectory.appending(path: "grid2-preferences.before.xml"))
    }

    private static func registryKey(_ names: [String], in root: XMLElement) -> XMLElement? {
        names.reduce(Optional(root)) { parent, name in
            let matches = parent?.elements(forName: "key").filter { $0.attribute(forName: "name")?.stringValue == name }
            return matches?.count == 1 ? matches?.first : nil
        }
    }

    private static func apply(_ values: [String: String], ofType type: String, to key: XMLElement) throws -> Bool {
        var changed = false
        for (name, value) in values {
            let entries = key.elements(forName: "value").filter { $0.attribute(forName: "name")?.stringValue == name }
            guard entries.count == 1, let entry = entries.first,
                  entry.attribute(forName: "type")?.stringValue == type,
                  entry.children?.allSatisfy({ $0.kind == .text }) == true else {
                throw LauncherError("Unexpected GRID 2 preference \(name). Use the game’s graphics menu.")
            }
            if entry.stringValue != value {
                entry.stringValue = value
                changed = true
            }
        }
        return changed
    }

    static func disableTessellation(in file: URL, backupDirectory: URL) throws -> Change? {
        let (original, xml) = try read(file)
        guard let root = xml.rootElement(), root.name == "hardware_settings_config",
              root.attribute(forName: "version")?.stringValue == "11" else {
            throw LauncherError("Unrecognized GRID 2 graphics settings. Apply Low for Cloth and Water in the game menu.")
        }
        let switches = try ["cloth", "water"].map { name -> XMLNode in
            let elements = root.elements(forName: name)
            guard elements.count == 1, let attribute = elements[0].attribute(forName: "tessellation"),
                  attribute.stringValue == "true" || attribute.stringValue == "false" else {
                throw LauncherError("Unexpected \(name) setting. Apply Low for Cloth and Water in the game menu.")
            }
            return attribute
        }
        guard switches.contains(where: { $0.stringValue == "true" }) else { return nil }
        for setting in switches { setting.stringValue = "false" }
        return try write(xml, original: original, file: file,
                         backup: backupDirectory.appending(path: "hardware_settings_config.before.xml"))
    }

    private static func read(_ file: URL) throws -> (Data, XMLDocument) {
        let attributes = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard attributes.isRegularFile == true, attributes.isSymbolicLink != true else {
            throw LauncherError("GRID 2 settings must be a regular file. Use the game’s graphics menu.")
        }
        let original = try Data(contentsOf: file)
        let xml = try XMLDocument(data: original, options: [.nodePreserveAll, .nodeLoadExternalEntitiesNever])
        guard xml.dtd == nil else {
            throw LauncherError("Unrecognized GRID 2 settings document. Use the game’s graphics menu.")
        }
        return (original, xml)
    }

    private static func write(_ xml: XMLDocument, original: Data, file: URL, backup: URL) throws -> Change {
        let updated = xml.xmlData(options: [.nodePreserveAll])
        try original.write(to: backup, options: .withoutOverwriting)
        guard try Data(contentsOf: file) == original else {
            throw LauncherError("GRID 2 settings changed while applying the preset. Retry once the game is closed.")
        }
        try updated.write(to: file, options: .atomic)
        return Change(file: file, original: original, updated: updated)
    }

    static func restore(_ changes: [Change]) throws {
        var failure: Error?
        for change in changes.reversed() {
            // Leave changes written independently after the launcher's write.
            guard (try? Data(contentsOf: change.file)) == change.updated else { continue }
            do { try change.original.write(to: change.file, options: .atomic) }
            catch { failure = error }
        }
        if let failure {
            throw LauncherError("Couldn’t restore GRID 2 settings: \(failure.localizedDescription). Backups are beside the session log.")
        }
    }
}

private extension FileHandle {
    convenience init(forWritingTo url: URL, creatingWith header: String) throws {
        try Data(header.utf8).write(to: url, options: .withoutOverwriting)
        try self.init(forWritingTo: url)
        try seekToEnd()
    }
}
