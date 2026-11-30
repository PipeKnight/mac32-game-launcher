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
        settingsFile: URL?, terminated: @escaping @Sendable (String) -> Void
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

        let change = try settingsFile.flatMap {
            try GridSettings.disableTessellation(in: $0, backupDirectory: log.deletingLastPathComponent())
        }
        do {
            try process.run()
        } catch {
            // Restore only our own write. A running game or another editor may
            // already have updated the file independently.
            if let settingsFile, let change, (try? Data(contentsOf: settingsFile)) == change.updated {
                try change.original.write(to: settingsFile, options: .atomic)
            }
            throw error
        }
        return process
    }
}

enum GridSettings {
    struct Change {
        let original: Data
        let updated: Data
    }

    static var file: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(
            path: "Library/Application Support/Feral Interactive/Grid 2/HardwareSettings/hardware_settings_config.xml"
        )
    }

    static func disableTessellation(in file: URL, backupDirectory: URL) throws -> Change? {
        let attributes = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard attributes.isRegularFile == true, attributes.isSymbolicLink != true else {
            throw LauncherError("GRID 2 settings must be a regular file. Apply Low for Cloth and Water in the game menu.")
        }
        let original = try Data(contentsOf: file)
        let xml = try XMLDocument(data: original, options: [.nodePreserveAll, .nodeLoadExternalEntitiesNever])
        guard xml.dtd == nil, let root = xml.rootElement(), root.name == "hardware_settings_config",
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
        let updated = xml.xmlData(options: [.nodePreserveAll])
        let backup = backupDirectory.appending(path: "hardware_settings_config.before.xml")
        try original.write(to: backup, options: .withoutOverwriting)
        guard try Data(contentsOf: file) == original else {
            throw LauncherError("GRID 2 settings changed while applying the preset. Retry once the game is closed.")
        }
        try updated.write(to: file, options: .atomic)
        return Change(original: original, updated: updated)
    }
}

private extension FileHandle {
    convenience init(forWritingTo url: URL, creatingWith header: String) throws {
        try Data(header.utf8).write(to: url, options: .withoutOverwriting)
        try self.init(forWritingTo: url)
        try seekToEnd()
    }
}
