import CoreGraphics
import Foundation

@main
enum Smoke {
    static func main() {
        do {
            try run()
        } catch {
            FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }

    static func run() throws {
        let args = Array(CommandLine.arguments.dropFirst())
        switch args.first {
        case "--grid-editions" where args.count == 3 || args.count == 4:
            let editions = ["GRID · Extracted-data edition", "GRID · Retail disk-image edition"]
            for (index, pair) in zip(args.dropFirst(1).prefix(2), editions).enumerated() {
                let (path, expected) = pair
                let identity = try GameIdentity.read(URL(fileURLWithPath: path))
                try expect(identity.edition?.name == expected, "original GRID edition is identified")
                try expect(identity.build == "32756", "original GRID build tag is shown")
                if index == 0 {
                    let profile = try identity.match()
                    try expect(profile.steamID == nil && profile.freshHelper, "extracted GRID uses a fresh standalone helper")
                    try expect(profile.environment == ["MAC32_NATIVE_CARBON_QUEUE": "1",
                                                       "MAC32_GRID_COMPAT_INPUT": "1",
                                                       "MAC32_KEEP_SYSTEM_CURSOR": "1"],
                               "extracted GRID receives the qualified runtime settings")
                    if args.count == 4 { try checkGridHelper(identity, profile: profile, launcher: args[3]) }
                } else {
                    try expect((try? identity.match()) == nil, "retail GRID stays unsupported")
                }
                let draft = GameIdentity.issueURL(for: identity)
                let body = URLComponents(url: draft, resolvingAgainstBaseURL: false)?.queryItems?
                    .first(where: { $0.name == "body" })?.value ?? ""
                try expect(body.contains(expected) && !body.contains(identity.app.path),
                           "issue includes the detected edition without the local path")
                print("\(expected) (\(identity.build), \(identity.architectureLabel))")
            }
            try checkOriginalGridStartupSettings()
            print("Extracted GRID matched; retail GRID rejected; startup preferences and rollback passed.")
        case "--reject" where args.count > 1:
            for path in args.dropFirst() {
                let identity = try GameIdentity.read(URL(fileURLWithPath: path))
                try expect((try? identity.match()) == nil, "unsupported edition is rejected")
                try expect(!identity.architectures.isEmpty, "unsupported edition still reports its architecture")
                print("Rejected \(identity.bundleID) (\(identity.build), \(identity.architectureLabel))")
            }
        case "--launch" where args.count == 4:
            let identity = try GameIdentity.read(URL(fileURLWithPath: args[1]))
            let profile = try identity.match()
            let contents = URL(fileURLWithPath: args[2]).appending(path: "Contents")
            let game = try PreparedGame.prepare(
                identity, profile: profile, runtime: contents.appending(path: "Helpers/Mac32.app"),
                entitlements: contents.appending(path: "Resources/runtime.entitlements"),
                logs: URL(fileURLWithPath: args[3]), freshPreferences: true
            )
            print(game.log.path)
            let exited = DispatchSemaphore(value: 0)
            let process = try game.start { result in
                print(result)
                exited.signal()
            }
            fflush(nil)
            if exited.wait(timeout: .now() + 120) == .timedOut {
                process.terminate()
                process.waitUntilExit()
                throw LauncherError("Startup probe timed out.")
            }
            try expect(process.terminationReason == .exit && process.terminationStatus == 0, "normal game exit")
        default:
            try checkSettings()
            try checkRecommendedGridSettings()
            for path in args {
                let identity = try GameIdentity.read(URL(fileURLWithPath: path))
                let profile = try identity.match()
                let executable = try GameIdentity.binaryURL(in: identity.app, named: identity.executable)
                let fromExecutable = try GameIdentity.read(executable).match()
                try expect(fromExecutable == profile, "bundle and main executable select the same profile")
                let draft = GameIdentity.issueURL(for: identity)
                let body = URLComponents(url: draft, resolvingAgainstBaseURL: false)?.queryItems?
                    .first(where: { $0.name == "body" })?.value ?? ""
                try expect(body.contains(identity.sha256) && !body.contains(identity.app.path),
                           "issue contains the fingerprint without the local path")
                try expect(rejectsModifiedBuild(identity), "modified release metadata is rejected")
                let differentFingerprint = GameIdentity(
                    app: identity.app, bundleID: identity.bundleID, version: identity.version,
                    build: identity.build, executable: identity.executable, architectures: identity.architectures,
                    sha256: String(repeating: "0", count: 64), edition: identity.edition
                )
                let fingerprintRequired = profile.requiredSHA256 != nil
                try expect(((try? differentFingerprint.match()) == nil) == fingerprintRequired,
                           "fingerprints are required only for profiles with executable-specific patches")
                print("Matched \(profile.name) (\(profile.editionLabel))")
            }
            print("Smoke checks passed.")
        }
    }

    static func rejectsModifiedBuild(_ identity: GameIdentity) -> Bool {
        let differentBuild = GameIdentity(
            app: identity.app, bundleID: identity.bundleID, version: identity.version,
            build: identity.build + ".different", executable: identity.executable,
            architectures: identity.architectures, sha256: identity.sha256,
            edition: identity.edition
        )
        return (try? differentBuild.match()) == nil
    }

    static func checkGridHelper(_ identity: GameIdentity, profile: GameProfile, launcher: String) throws {
        let contents = URL(fileURLWithPath: launcher).appending(path: "Contents")
        let logs = FileManager.default.temporaryDirectory
            .appending(path: "mac32-grid-helper-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: logs) }
        let identifiers = try (1...2).map { _ in
            let game = try PreparedGame.prepare(
                identity, profile: profile, runtime: contents.appending(path: "Helpers/Mac32.app"),
                entitlements: contents.appending(path: "Resources/runtime.entitlements"), logs: logs
            )
            let plist = game.executable.deletingLastPathComponent().deletingLastPathComponent()
                .appending(path: "Info.plist")
            return (try PropertyListSerialization.propertyList(from: Data(contentsOf: plist), format: nil)
                    as? [String: Any])?["CFBundleIdentifier"] as? String
        }
        try expect(identifiers.allSatisfy { $0?.hasPrefix("\(profile.helperID).test") == true }
                   && identifiers[0] != identifiers[1], "the production path signs a fresh GRID helper every run")
        print("Two production GRID helpers passed strict code-signature verification with distinct bundle IDs.")
    }

    static func checkOriginalGridStartupSettings() throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "mac32-original-grid-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let settings = directory.appending(path: "Profile")
        let file = settings.appending(path: "Preferences Data")
        let seed = try OriginalGridSettings.disableStartupUpdate(in: settings, backupDirectory: directory)
        try expect(seed != nil && seed?.original == nil, "a missing test profile is seeded")
        let startup = "/registry/key[@name='HKEY_CURRENT_USER']/key[@name='Software']"
            + "/key[@name='Original Developer']/key[@name='GRID']/key[@name='Setup']"
        let entries = try XMLDocument(contentsOf: file).nodes(forXPath: "\(startup)/value[@name='SUCheckAtStartup']")
        try expect(entries.count == 1 && entries.first?.stringValue == "0", "seed sets the game’s updater key")
        try SettingsChange.restore([seed].compactMap { $0 })
        try expect(!FileManager.default.fileExists(atPath: file.path), "failed launch rolls back a new file")
        let original = Data("""
            <registry><key name="HKEY_CURRENT_USER"><key name="Software"><key name="Original Developer">
            <key name="GRID"><key name="Setup">
              <value name="SUCheckAtStartup" type="integer">1</value>
              <value name="UseSparkle" type="integer">1</value>
              <value name="ScreenW" type="integer">1280</value>
            </key></key></key></key></key></registry>
            """.utf8)
        try original.write(to: file)
        guard let change = try OriginalGridSettings.disableStartupUpdate(in: settings, backupDirectory: directory) else {
            throw LauncherError("Smoke check failed: original GRID startup preparation did not change preferences")
        }
        let backup = try Data(contentsOf: directory.appending(path: "grid-preferences.before.xml"))
        try expect(backup == original, "the existing GRID preferences are backed up byte for byte")
        let updated = try XMLDocument(contentsOf: file)
        for (name, value) in ["SUCheckAtStartup": "0", "UseSparkle": "1", "ScreenW": "1280"] {
            let entries = try updated.nodes(forXPath: "\(startup)/value[@name='\(name)']")
            try expect(entries.count == 1 && entries.first?.stringValue == value, "original GRID preference \(name)")
        }
        let repeated = try OriginalGridSettings.disableStartupUpdate(in: settings, backupDirectory: directory)
        try expect(repeated == nil, "startup preparation needs no write once the updater is off")
        try SettingsChange.restore([change])
        let restored = try Data(contentsOf: file)
        try expect(restored == original, "failed launch rolls back existing preferences")
    }

    static func checkSettings() throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "mac32-smoke-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appending(path: "hardware_settings_config.xml")
        let configuration = """
            <?xml version="1.0" encoding="UTF-8"?>
            <hardware_settings_config version="11">
              <graphics_card><resolution width="1920" height="1080" multisampling="off" /></graphics_card>
              <cloth enabled="true" tessellation="true" detail="1" />
              <water update="true" detail="1" tessellation="true" />
            </hardware_settings_config>
            """
        let original = Data(configuration.utf8)
        try original.write(to: file)
        let change = try GridSettings.disableTessellation(in: file, backupDirectory: directory)
        try expect(change != nil, "first settings application makes a change")
        let backup = try Data(contentsOf: directory.appending(path: "hardware_settings_config.before.xml"))
        try expect(backup == original, "original settings backup is byte-identical")
        let root = try XMLDocument(contentsOf: file).rootElement()
        for name in ["cloth", "water"] {
            let element = root?.elements(forName: name).first
            try expect(element?.attribute(forName: "tessellation")?.stringValue == "false", "\(name) disabled")
            try expect(element?.attribute(forName: "detail")?.stringValue == "1", "\(name) detail retained")
        }
        let resolution = root?.elements(forName: "graphics_card").first?.elements(forName: "resolution").first
        try expect(resolution?.attribute(forName: "width")?.stringValue == "1920", "resolution retained")
        try expect(resolution?.attribute(forName: "multisampling")?.stringValue == "off", "antialiasing retained")
        let repeatChange = try GridSettings.disableTessellation(in: file, backupDirectory: directory)
        try expect(repeatChange == nil, "second settings application needs no write")
        let unsupported = Data(configuration.replacingOccurrences(of: #"version="11""#, with: #"version="12""#).utf8)
        try unsupported.write(to: file)
        do {
            _ = try GridSettings.disableTessellation(in: file, backupDirectory: directory)
            throw LauncherError("Smoke check failed: unknown configuration version was accepted")
        } catch let error as LauncherError {
            try expect(error.localizedDescription.hasPrefix("Unrecognized GRID 2"), "unknown configuration version is rejected")
        }
        let unchanged = try Data(contentsOf: file)
        try expect(unchanged == unsupported, "unknown configuration is left intact")
    }

    static func expect(_ condition: Bool, _ description: String) throws {
        guard condition else { throw LauncherError("Smoke check failed: \(description)") }
    }

    static func checkRecommendedGridSettings() throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "mac32-grid-preset-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appending(path: "Preferences Data")
        let quality = [
            "AdvancedFog", "AmbientOcclusion", "Anisotropic", "Cloth", "Crowd", "GroundCover", "NightLighting",
            "Objects", "Particles", "PostProcess", "Shadows", "Skidmarks", "Trees", "VehicleReflections", "Vehicles", "Water",
        ]
        let original = Data("""
            <registry><key name="HKEY_CURRENT_USER"><key name="Software">
              <key name="Feral Interactive"><key name="Grid 2"><key name="Setup">
                <value name="ScreenW" type="integer">1920</value>
                <value name="ScreenH" type="integer">1080</value>
                <value name="FullScreen" type="integer">0</value>
                \(quality.map { "<value name=\"\($0)\" type=\"string\">high</value>" }.joined())
                <value name="PauseOnSuspend" type="integer">1</value>
              </key></key></key>
              <key name="IndirectX"><key name="Direct3D"><key name="Config">
                <value name="FSAALevel" type="integer">0</value>
              </key></key></key>
            </key></key></registry>
            """.utf8)
        try original.write(to: file)
        let retinaSize = CGSize(width: 1512, height: 982)
        let unavailable = GridSettings.options(screenSize: nil, settingsDirectory: directory)
        try expect(unavailable.count == 1 && unavailable[0].unavailableReason != nil,
                   "the preset is disabled when the display is not qualified")
        let options = GridSettings.options(screenSize: retinaSize, settingsDirectory: directory)
        try expect(options.count == 1 && options[0].id == "recommended" && options[0].unavailableReason == nil,
                   "the profile offers the Retina preset with an initialized settings file")
        guard let change = try options[0].apply(directory) else {
            throw LauncherError("Smoke check failed: GRID 2 preset did not change the profile")
        }
        let backup = try Data(contentsOf: directory.appending(path: "grid2-preferences.before.xml"))
        try expect(backup == original, "original GRID 2 preferences backed up byte for byte")
        let xml = try XMLDocument(contentsOf: file)
        for (name, value) in [
            "ScreenW": "1512", "ScreenH": "982", "FullScreen": "1", "FSAALevel": "2",
            "Cloth": "low", "Water": "low", "PauseOnSuspend": "1",
        ] {
            let entries = try xml.nodes(forXPath: "//value[@name='\(name)']")
            try expect(entries.count == 1 && entries.first?.stringValue == value, "GRID 2 preference \(name)")
        }
        let repeatChange = try GridSettings.applyRecommendation(in: file, backupDirectory: directory)
        try expect(repeatChange == nil, "GRID 2 recommendation reapplies without a write")
        try SettingsChange.restore([change])
        let restored = try Data(contentsOf: file)
        try expect(restored == original, "failed launch can restore original GRID 2 preferences")
    }
}
