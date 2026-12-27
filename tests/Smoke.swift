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
        case "--helper-domain":
            guard var profile = GameProfileCatalog.launchable.first(where: { $0.usesHelperPreferences && !$0.freshHelper }) else {
                throw LauncherError("No preference-backed Steam profile.")
            }
            let first = try PreparedGame.signedHelperID(for: profile)
            let second = try PreparedGame.signedHelperID(for: profile)
            let fresh = try PreparedGame.signedHelperID(for: profile, freshPreferences: true)
            try expect(first == second && fresh.hasPrefix(profile.helperID + ".test") && fresh != first,
                       "stable preference domain with a fresh override")
            profile.usesHelperPreferences = false
            try expect(try PreparedGame.signedHelperID(for: profile) == profile.helperID, "ordinary profile unchanged")
            profile.freshHelper = true
            try expect(try PreparedGame.signedHelperID(for: profile).hasPrefix(profile.helperID + ".test"),
                       "per-launch helpers remain fresh")
            print(first)
        case "--prepare-domain" where args.count == 3:
            let identity = try GameIdentity.read(URL(fileURLWithPath: args[1]))
            let profile = try identity.match()
            try expect(profile.usesHelperPreferences && !profile.freshHelper && profile.runtime == .mac32,
                       "expected a stable mac32 helper preference domain")
            let contents = URL(fileURLWithPath: args[2]).appending(path: "Contents")
            let logs = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: logs) }
            let expected = try PreparedGame.signedHelperID(for: profile)
            for fresh in [false, true, false] {
                let game = try PreparedGame.prepare(
                    identity, profile: profile, runtime: contents.appending(path: "Helpers/Mac32.app"),
                    entitlements: contents.appending(path: "Resources/runtime.entitlements"),
                    logs: logs, freshPreferences: fresh
                )
                let plist = game.executable.deletingLastPathComponent().deletingLastPathComponent()
                    .appending(path: "Info.plist")
                let info = try PropertyListSerialization.propertyList(from: Data(contentsOf: plist), format: nil)
                    as? [String: Any]
                let id = info?["CFBundleIdentifier"] as? String ?? ""
                try expect(fresh ? id.hasPrefix(profile.helperID + ".test") : id == expected,
                           "signed helper has the expected preference domain")
            }
            print(expected)
        case "--supported-games" where args.count == 2:
            try checkSupportedGames(readme: args[1])
        case "--steam-library" where args.count == 1 || args.count == 2:
            try checkSteamLibrary()
            if args.count == 2 {
                let games = SteamLibrary.installedMacGames(at: URL(fileURLWithPath: args[1]))
                let grid2 = games.filter { $0.appID == "44350" }.compactMap { game in
                    try? GameIdentity.read(game.app).match()
                }
                try expect(grid2.contains { $0.steamID == "44350" }, "discovered GRID 2 selects its verified profile")
                let saga = games.filter { $0.appID == "32440" }.compactMap { game in
                    try? GameIdentity.read(game.app).match()
                }
                try expect(saga.contains { GameProfileCatalog.supported.contains($0) && $0.isolatedSteamSaves },
                           "discovered Saga selects its verified profile with isolated saves")
                print("Found \(games.count) Mac bundles; GRID 2 and Saga matched their verified profiles.")
            }
        case "--runtime-payload" where args.count == 4:
            let manifest = URL(fileURLWithPath: args[3])
            let good = try RuntimePayload.verify(in: URL(fileURLWithPath: args[1]), manifest: manifest)
            try expect(good.files.count == RuntimePayload.required.count, "runtime includes all guest libraries")
            try expect((try? RuntimePayload.verify(in: URL(fileURLWithPath: args[2]), manifest: manifest)) == nil,
                       "a changed guest library invalidates the payload")
            if good.source != nil {
                let entry = try good.sourceEntry(in: manifest.deletingLastPathComponent())
                let files = FileManager.default
                let root = files.temporaryDirectory.appending(path: UUID().uuidString)
                try files.createDirectory(at: root, withIntermediateDirectories: false)
                defer { try? files.removeItem(at: root) }
                try files.createDirectory(at: root.appending(path: "Source"), withIntermediateDirectories: false)
                let test = root.appending(path: "Source/hl2_osx")
                try files.createSymbolicLink(at: test, withDestinationURL: entry)
                try expect((try? good.sourceEntry(in: root)) == nil, "linked Source entry refused")
                try files.removeItem(at: test)
                var data = try Data(contentsOf: entry)
                data[data.count-1] ^= 1
                try data.write(to: test)
                try expect((try? good.sourceEntry(in: root)) == nil, "changed Source entry refused")
                print("Verified Source entry; symlink and single-byte modification refused.")
            }
            print("Verified runtime payload \(good.revision); mismatched copy refused.")
        case "--saga-preparation" where args.count == 2 || args.count == 5:
            let identity = try GameIdentity.read(URL(fileURLWithPath: args[1]))
            guard let preparation = identity.edition?.preparation, preparation.inputKind == .compatibilityLoader else {
                throw LauncherError("The original Steam edition did not offer the 32-bit Ports recipe.")
            }
            let profile = try identity.match()
            try expect(profile.experimental && !GameProfileCatalog.supported.contains(profile),
                       "Saga remains outside the verified edition list")
            print("Steam Saga \(identity.build) recognized for experimental copy preparation.")
            if args.count == 5 {
                let resources = URL(fileURLWithPath: args[2]).appending(path: "Contents/Resources")
                let destination = URL(fileURLWithPath: args[3])
                let log = URL(fileURLWithPath: args[4])
                let copy = try preparation.prepare(selection: identity, input: nil, destination: destination,
                                                   resources: resources, log: log)
                let prepared = try GameIdentity.read(copy)
                try expect(prepared.architectures == ["x86_64"], "the copy uses the bundled Intel loader")
                let image = copy.appending(path: "Contents/SharedSupport/LEGOCompleteSaga.image")
                try expect(try GameIdentity.hash(image) == identity.sha256, "the copied i386 game image is byte-identical")
                try expect(try GameIdentity.read(identity.app).sha256 == identity.sha256, "original player stays unchanged")
                let loader = try GameIdentity.binaryURL(in: copy, named: prepared.executable)
                let loaderHash = try GameIdentity.hash(loader)
                let bundled = resources.deletingLastPathComponent().appending(path: "Helpers/game_loader")
                // Packaging signs the copied executable again; validate the architecture and
                // test that refusing a second preparation leaves this signed output in place.
                try expect(GameIdentity.architectures(of: bundled) == ["x86_64"], "the launcher includes an Intel loader")
                let repeatLog = log.deletingLastPathComponent()
                    .appending(path: "\(log.deletingPathExtension().lastPathComponent)-existing-output.log")
                let repeated = try? preparation.prepare(selection: identity, input: nil, destination: destination,
                                                        resources: resources, log: repeatLog)
                try expect(repeated == nil && (try String(contentsOf: repeatLog, encoding: .utf8)).contains("FileExistsError"),
                           "preparation refuses to replace an existing output")
                try expect(try GameIdentity.hash(loader) == loaderHash, "refusal leaves the existing copy intact")
                print("Steam Saga copy prepared with the bundled loader; existing output refused and preserved.")
            }
        case "--shadowrun-preparation" where args.count == 6:
            let identity = try GameIdentity.read(URL(fileURLWithPath: args[1]))
            guard let preparation = identity.edition?.preparation else {
                throw LauncherError("Shadowrun’s original i386 build was not recognized.")
            }
            try expect((try? identity.match()) == nil, "experimental preparation stays out of verified profiles")
            let input = URL(fileURLWithPath: args[2])
            let destination = URL(fileURLWithPath: args[3])
            let resources = URL(fileURLWithPath: args[4])
            let log = URL(fileURLWithPath: args[5])
            let copy = try preparation.prepare(selection: identity, input: input, destination: destination,
                                               resources: resources, log: log)
            let prepared = try GameIdentity.read(copy)
            try expect(prepared.architectures.contains("x86_64") && prepared.edition?.preparation == nil,
                       "the Rosetta copy has a 64-bit player and does not offer re-patching")
            try expect(try GameIdentity.read(identity.app).sha256 == identity.sha256, "original player stays unchanged")
            print("Shadowrun selected through the profile catalog; signed Rosetta copy prepared.")
        case "--dirt3-settings" where args.count == 3:
            let identity = try GameIdentity.read(URL(fileURLWithPath: args[1]))
            let profile = try identity.match()
            try expect(profile.steamID == "321040" && profile.build == "92701.18470.3", "DiRT 3 Steam Mac profile")
            try expect(profile.environment["MAC32_DIRT3_WINDOW_MODE"] == "fullscreen",
                       "DiRT 3 defaults to fullscreen")
            try checkDirt3Settings(identity, profile: profile, source: URL(fileURLWithPath: args[2]))
        case "--grid-editions" where args.count == 3 || args.count == 4:
            let editions = ["GRID · Extracted-data edition", "GRID · Retail disk-image edition"]
            for (index, pair) in zip(args.dropFirst(1).prefix(2), editions).enumerated() {
                let (path, expected) = pair
                let identity = try GameIdentity.read(URL(fileURLWithPath: path))
                try expect(identity.edition?.name == expected, "original GRID edition is identified")
                try expect(identity.build == "32756", "original GRID build tag is shown")
                try checkGridPatchSites(try GameIdentity.binaryURL(in: identity.app, named: identity.executable))
                if index == 0 {
                    let profile = try identity.match()
                    try expect(profile.steamID == nil && profile.freshHelper, "extracted GRID uses a fresh standalone helper")
                    try expect(profile.environment == ["MAC32_NATIVE_CARBON_QUEUE": "1",
                                                        "MAC32_GRID_COMPAT_INPUT": "1",
                                                        "MAC32_KEEP_SYSTEM_CURSOR": "1"],
                                "extracted GRID receives the qualified runtime settings")
                    let options = GameProfileCatalog.settings(for: profile, screenSize: nil)
                    try expect(options.map(\.id) == ["windowed"] && !options[0].selectedByDefault,
                               "the catalog offers optional windowed Play for extracted GRID")
                    if args.count == 4 { try checkGridHelper(identity, profile: profile, launcher: args[3]) }
                } else {
                    let profile = try identity.match()
                    try expect(profile == OriginalGridBoxedProfile.edition,
                               "the boxed edition has its own launch profile")
                    try expect(GameProfileCatalog.supported.contains(profile),
                               "Supported Games includes the verified boxed edition")
                    try expect(GameProfileCatalog.readOnlyDataImage(for: profile, app: identity.app) != nil,
                               "the boxed edition launches from its original disk image")
                }
                let draft = GameIdentity.issueURL(for: identity)
                let body = URLComponents(url: draft, resolvingAgainstBaseURL: false)?.queryItems?
                    .first(where: { $0.name == "body" })?.value ?? ""
                try expect(body.contains(expected) && !body.contains(identity.app.path),
                           "issue includes the detected edition without the local path")
                print("\(expected) (\(identity.build), \(identity.architectureLabel))")
            }
            try checkOriginalGridStartupSettings()
            print("Extracted and boxed GRID matched separately; startup preferences and rollback passed.")
        case "--reject" where args.count > 1:
            for path in args.dropFirst() {
                let identity = try GameIdentity.read(URL(fileURLWithPath: path))
                try expect((try? identity.match()) == nil, "unsupported edition is rejected")
                try expect(!identity.architectures.isEmpty, "unsupported edition still reports its architecture")
                print("Rejected \(identity.bundleID) (\(identity.build), \(identity.architectureLabel))")
            }
        case "--launch" where args.count == 4, "--saga-startup" where args.count == 5:
            let identity = try GameIdentity.read(URL(fileURLWithPath: args[1]))
            let profile = try identity.match()
            let sagaStartup = args.first == "--saga-startup"
            if sagaStartup {
                try expect(profile.steamID == "32440" && profile.isolatedSteamSaves,
                           "Saga launch requires the isolated Steam profile")
                let profiles = URL(fileURLWithPath: args[4])
                try FileManager.default.createDirectory(at: profiles, withIntermediateDirectories: false,
                                                        attributes: [.posixPermissions: 0o700])
            }
            let contents = URL(fileURLWithPath: args[2]).appending(path: "Contents")
            let game = try PreparedGame.prepare(
                identity, profile: profile, runtime: contents.appending(path: "Helpers/Mac32.app"),
                entitlements: contents.appending(path: "Resources/runtime.entitlements"),
                logs: URL(fileURLWithPath: args[3]), freshPreferences: true
            )
            print(game.log.path)
            let exited = DispatchSemaphore(value: 0)
            let settings = sagaStartup ? [GameSetting(id: "startup-trace", label: "Muted startup trace", environment: [
                "MAC32_SOUND_MANAGER_MUTE": "1",
                "MAC32_STEAMARGS": "BIsSubscribedApp"
            ])] : []
            let profiles = sagaStartup ? URL(fileURLWithPath: args[4]) : nil
            let process = try game.start(settings: settings, profilesDirectory: profiles) { result in
                print(result)
                exited.signal()
            }
            fflush(nil)
            let timedOut = exited.wait(timeout: .now() + (sagaStartup ? 20 : 120)) == .timedOut
            if timedOut {
                process.terminate()
                process.waitUntilExit()
                if !sagaStartup { throw LauncherError("Startup probe timed out.") }
            }
            if let profiles {
                try expect(timedOut || (process.terminationReason == .exit && process.terminationStatus == 0),
                           "Saga stays running or quits normally")
                let log = try String(contentsOf: game.log, encoding: .utf8)
                try expect(log.contains("steam: loaded host") && log.contains("STEAMREMOTESTORAGE_INTERFACE_VERSION013: 61 slots")
                           && log.contains("[steamargs] BIsSubscribedApp: 00007eb8"),
                           "Saga reaches the genuine Steam client, calls its ownership check, and sets up local storage")
                let preferences = profiles.appending(path: "32440/Home/Library/Application Support/"
                    + "Feral Interactive/LEGO Star Wars Saga/Preferences Data")
                try expect(FileManager.default.isReadableFile(atPath: preferences.path),
                           "the original game wrote preferences into the disposable profile")
                print("Saga in-place startup reached Steam and wrote isolated preferences. No game-menu exit was tested.")
            } else {
                try expect(process.terminationReason == .exit && process.terminationStatus == 0, "normal game exit")
            }
        default:
            try checkHelperDomains()
            try checkSettings()
            try checkRecommendedGridSettings()
            try checkFrameRate()
            try checkNestedLocks()
            try checkLinkedBundle()
            for profile in GameProfileCatalog.launchable {
                let windowOptions = GameProfileCatalog.settings(for: profile, screenSize: nil)
                    .filter { $0.id == GameSetting.windowed.id }
                try expect(windowOptions.count == 1 && !windowOptions[0].selectedByDefault
                           && windowOptions[0].unavailableReason == nil,
                           "\(profile.name) has one unchecked display toggle")
            }
            var display = Dirt3Profile.steam.environment
            GameProfileCatalog.configureDisplay(for: Dirt3Profile.steam, windowed: true, environment: &display)
            try expect(display["MAC32_DIRT3_WINDOW_MODE"] == "windowed", "DiRT 3 inherits the checkbox")
            GameProfileCatalog.configureDisplay(for: Dirt3Profile.steam, windowed: false, environment: &display)
            try expect(display["MAC32_DIRT3_WINDOW_MODE"] == "fullscreen", "DiRT 3 can return to fullscreen")
            for path in args {
                let identity = try GameIdentity.read(URL(fileURLWithPath: path))
                let profile = try identity.match()
                if AmnesiaProfile.editions.contains(profile) {
                    try checkAmnesiaDisplay(identity.app, profile: profile)
                }
                if ["liblist.gam", "gameinfo.txt"].contains(identity.app.lastPathComponent), let steamID = profile.steamID {
                    let install = identity.app.deletingLastPathComponent().deletingLastPathComponent()
                    try expect(GameProfileCatalog.dataGameSelection(in: install, steamID: steamID) == identity.app,
                               "the Steam app ID selects the correct game data marker")
                } else {
                    let executable = try GameIdentity.binaryURL(in: identity.app, named: identity.executable)
                    let fromExecutable = try GameIdentity.read(executable).match()
                    try expect(fromExecutable == profile, "bundle and main executable select the same profile")
                }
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

    static func checkHelperDomains() throws {
        let files = FileManager.default
        let dir = files.temporaryDirectory.appending(path: UUID().uuidString)
        try files.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: dir) }
        func identifier(_ home: URL?) throws -> String {
            let process = Process()
            let pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
            process.arguments = ["--helper-domain"]
            var env = ProcessInfo.processInfo.environment
            env["CFFIXED_USER_HOME"] = home?.path
            if let home { env["HOME"] = home.path }
            process.environment = env
            process.standardOutput = pipe
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            try expect(process.terminationStatus == 0, "helper domain probe exited normally")
            return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let other = dir.appending(path: "second home")
        try files.createDirectory(at: other, withIntermediateDirectories: false)
        let alias = dir.appending(path: "link")
        try files.createSymbolicLink(at: alias, withDestinationURL: other)
        let normal = try identifier(nil)
        let a = try identifier(dir)
        let b = try identifier(other)
        let again = try identifier(alias)
        let prefix = normal + ".home"
        try expect(!normal.isEmpty && a != b && b == again, "distinct homes and a stable canonical domain")
        for id in [a, b] {
            try expect(id.hasPrefix(prefix) && id.count == prefix.count + 32 && id.suffix(32).allSatisfy(\.isHexDigit),
                       "alternate domain excludes the local path")
        }
    }

    static func checkLinkedBundle() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appending(path: UUID().uuidString)
        let source = root.appending(path: "Test Player.app")
        let data = source.appending(path: "Contents/Resources/Data")
        try files.createDirectory(at: data, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: root) }
        try Data([1]).write(to: data.appending(path: "level0"))
        try Data([2]).write(to: source.appending(path: "Contents/Info.plist"))
        let temporary = root.appending(path: "Temporary")
        let bundle = try PreparedGame.linkedBundle(app: source, temporary: temporary)
        for item in ["Resources", "Info.plist"] {
            let link = bundle.appending(path: "Contents/\(item)")
            let original = source.appending(path: "Contents/\(item)")
            let attributes = try link.resourceValues(forKeys: [.isSymbolicLinkKey])
            try expect(attributes.isSymbolicLink == true &&
                       link.resolvingSymlinksInPath().path == original.resolvingSymlinksInPath().path,
                       "original bundle entry linked")
        }
        let config = bundle.appending(path: "Contents/../DebugConfig.txt")
        try Data([3]).write(to: config)
        try expect(files.fileExists(atPath: bundle.appending(path: "DebugConfig.txt").path)
                   && !files.fileExists(atPath: source.appending(path: "DebugConfig.txt").path),
                   "parent traversal stays inside the temporary bundle")
        let stale = root.appending(path: "Stale")
        try files.createSymbolicLink(at: stale, withDestinationURL: source)
        for path in [temporary, stale] {
            try expect((try? PreparedGame.linkedBundle(app: source, temporary: path)) == nil,
                       "existing session data is never reused")
        }
        try expect(!files.fileExists(atPath: source.appending(path: source.lastPathComponent).path),
                   "a symlink cannot redirect a new bundle into the installation")
    }

    static func checkSupportedGames(readme: String) throws {
        let text = try String(contentsOfFile: readme, encoding: .utf8)
        guard let heading = text.range(of: "\n## Supported Games\n") else {
            throw LauncherError("README has no Supported Games section.")
        }
        let rows = text[heading.upperBound...].split(separator: "\n")
            .prefix { !$0.hasPrefix("#") }
            .filter { $0.hasPrefix("|") && $0 != "| Game | Status |" && $0 != "| --- | --- |" }
        let games = GameProfileCatalog.supported
        try expect(!games.isEmpty && rows.count == games.count, "README and Supported Games have the same size")
        try expect(Set(games.map(\.helperID)).count == games.count, "each edition has a distinct list ID")
        for (row, game) in zip(rows, games) {
            try expect(!game.experimental && GameProfileCatalog.launchable.contains(game),
                       "\(game.name) has a verified launch profile")
            if let benefit = GameProfileCatalog.improvement(for: game) {
                try expect(row.hasSuffix("| Optional · \(benefit) |"),
                           "README describes the verified improvement for \(game.name)")
            } else {
                try expect(!row.contains("| Optional · "), "\(game.name) needs a compatibility fix")
            }
            let title = game.name.replacingOccurrences(of: "|", with: "\\|")
            if let id = game.steamID, let build = game.steamBuild {
                try expect(row.hasPrefix("| \(title)<br>Steam `\(id)` / `\(build)`"),
                           "README matches \(game.name) · \(game.editionLabel)")
            } else {
                let edition = game.localEdition ?? "Standalone"
                try expect(game.steamID == nil && row.lowercased().hasPrefix("| \(title) (\(edition)".lowercased())
                           && row.contains("`\(game.version) (\(game.build))`"),
                           "README matches \(game.name) · \(game.editionLabel)")
            }
            print("\(game.name)\t\(game.editionLabel)")
        }
        print("Verified \(games.count) compatibility editions in README and Supported Games.")
    }

    static func checkSteamLibrary() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appending(path: "mac32-steam-\(UUID().uuidString)", directoryHint: .isDirectory)
        try files.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: root) }
        let primary = root.appending(path: "Steam")
        let external = root.appending(path: "External Library")
        let legacy = root.appending(path: "Legacy Library")
        let alias = root.appending(path: "External Alias")
        try files.createSymbolicLink(at: alias, withDestinationURL: external)

        func manifest(_ filenameID: Int, at library: URL, _ body: String) throws {
            let steamapps = library.appending(path: "steamapps")
            try files.createDirectory(at: steamapps, withIntermediateDirectories: true)
            try Data(body.utf8).write(to: steamapps.appending(path: "appmanifest_\(filenameID).acf"))
        }

        for (id, library, bundle) in [
            (10, primary, "Primary.app"),
            (20, external, "Nested/External.app"),
            (30, legacy, "Legacy.app"),
            (40, primary, "Malformed.app"),
            (50, primary, "ID mismatch.app"),
        ] {
            let contents = library.appending(path: "steamapps/common/Game \(id)/\(bundle)/Contents")
            try files.createDirectory(at: contents, withIntermediateDirectories: true)
            try Data("<plist version=\"1.0\"><dict/></plist>".utf8).write(to: contents.appending(path: "Info.plist"))
        }
        try manifest(10, at: primary, #""AppState" { "appid" "10" "installdir" "Game 10" "name" "Alpha" }"#)
        try manifest(20, at: external, #""AppState" { "appid" "20" "installdir" "Game 20" "name" "Beta \"Mac\"" }"#)
        try manifest(30, at: legacy, #"AppState { appid 30 installdir "Game 30" }"#)
        try manifest(40, at: primary, #""AppState" { "appid" "40" "installdir" "Game 40""#)
        try manifest(50, at: primary, #""AppState" { "appid" "51" "installdir" "Game 50" }"#)
        try manifest(60, at: primary, #""AppState" { "appid" "60" "installdir" "../common/Game 10" }"#)

        let libraries = primary.appending(path: "steamapps/libraryfolders.vdf")
        try Data("""
            \u{feff}// Steam libraries
            "libraryfolders"
            {
                "0" { "path" "\(primary.path)" }
                "1" { "path" "\(external.path)" "apps" { "20" "1" } }
                "2" "\(legacy.path)"
                "3" "\(alias.path)"
            }
            """.utf8).write(to: libraries)
        let games = SteamLibrary.installedMacGames(at: primary)
        try expect(games.map(\.appID) == ["10", "20", "30"], "Steam scans each valid library once and skips invalid manifests")
        try expect(games.map(\.name) == ["Alpha", "Beta \"Mac\"", "Game 30"], "Steam display names parse or fall back to the folder")
        try expect(games.map { $0.app.lastPathComponent } == ["Primary.app", "External.app", "Legacy.app"],
                   "Steam finds direct and nested Mac bundles")
        try expect(games[1].selectionLabel == "Steam 20 · External.app", "keep unique labels short")
        let second = external.appending(path: "steamapps/common/Game 20/External.app/Contents")
        try files.createDirectory(at: second, withIntermediateDirectories: true)
        try Data("<plist version=\"1.0\"><dict/></plist>".utf8).write(to: second.appending(path: "Info.plist"))
        let both = SteamLibrary.installedMacGames(at: primary, appID: "20")
        try expect(both.count == 2 && Set(both.map(\.selectionLabel)) == [
            "Steam 20 · Game 20/External.app", "Steam 20 · Nested/External.app"
        ], "distinguish two same-named apps in one installation without displaying the library path")
        try Data(#""libraryfolders" {"#.utf8).write(to: libraries)
        try expect(SteamLibrary.installedMacGames(at: primary).map(\.appID) == ["10"],
                   "default Steam library works even when the external library list is invalid")
        print("Steam discovery fixtures passed: default, external, legacy, duplicate and malformed entries.")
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

    static func checkGridPatchSites(_ executable: URL) throws {
        let bytes = try Data(contentsOf: executable)
        func matches(_ data: Data) -> Bool {
            data.withUnsafeBytes { grid_patch_sites_match($0.baseAddress, $0.count) }
        }
        try expect(matches(bytes), "both GRID call sites and imports match")

        var differentFile = bytes
        differentFile.append(0x5a)
        try expect(matches(differentFile), "GRID patch matching accepts a different file hash")

        for sequence in [
            Data([0xc7, 0x04, 0x24, 0x6d, 0x69, 0x74, 0x71, 0xe8, 0xe3, 0xe3, 0x2c, 0x00]),
            Data([0x89, 0xcf, 0xe8, 0xdb, 0x1f, 0x26, 0x00, 0x89, 0xf9, 0x83, 0xb9, 0xc0]),
            Data("_Gestalt\0".utf8),
            Data("_pthread_cond_timedwait\0".utf8),
        ] {
            var changed = bytes
            var replaced = false
            while let range = changed.range(of: sequence) {
                changed[range.lowerBound] ^= 0x80
                replaced = true
            }
            try expect(replaced && !matches(changed), "GRID patch matching rejects changed instructions or imports")
        }
        print("GRID instruction and import checks passed for \(executable.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().lastPathComponent).")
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
            let info = try PropertyListSerialization.propertyList(from: Data(contentsOf: plist), format: nil)
                as? [String: Any]
            try expect(info?["LSSupportsGameMode"] as? Bool == true,
                       "the signed game helper opts into macOS Game Mode")
            return info?["CFBundleIdentifier"] as? String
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
              <value name="SUCheckAtStartup" type="integer"/>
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

    static func checkNestedLocks() throws {
        let key = "MAC32_NESTED_CGL"
        let dxhr = DeusExHRProfile.steam
        var otherBuild = dxhr
        otherBuild.steamBuild = "other"
        try expect(GameProfileCatalog.supported.contains(dxhr), "the tested DXHR edition is supported")
        for profile in GameProfileCatalog.launchable + [otherBuild] {
            let settings = GameProfileCatalog.settings(for: profile, screenSize: nil)
            let options = settings.filter { $0.environment[key] != nil }
            let panel = settings.filter { $0.environment["MAC32_FRAME_RATE_PANEL"] != nil }
            let cache = settings.filter { $0.id == DeusExHRProfile.sharedConstants.id }
            try expect(profile.environment[key] == nil, "nested locks default to off for \(profile.name)")
            if profile == dxhr {
                try expect(options.count == 1 && !options[0].selectedByDefault
                           && options[0].unavailableReason == nil && options[0].environment == [key: "1"],
                           "DXHR offers one unchecked OpenGL lock option")
                let resources = URL(fileURLWithPath: "/Resources", isDirectory: true)
                try expect(cache.count == 1 && !cache[0].selectedByDefault && cache[0].environment.isEmpty
                           && cache[0].unavailableReason == nil, "DXHR shader cache is an independent opt-in")
                try expect(panel.count == 1 && !panel[0].selectedByDefault
                           && panel[0].environment == ["MAC32_FRAME_RATE_PANEL": "1"],
                           "DXHR frame rate display is independent of nested locks")
                for selected in [[], options, [.windowed] + options, [.windowed], cache, cache + options,
                                 panel, panel + options, panel + cache, []] {
                    let ids = Set(selected.map(\.id))
                    let root = try GameProfileCatalog.localMac32Runtime(
                        for: profile, optionIDs: ids, resources: resources)
                    let enabled = selected.contains { $0.environment[key] == "1" || $0.environment["MAC32_FRAME_RATE_PANEL"] == "1" }
                    try expect(root?.path == (enabled ? "/Resources/NestedCGL" : nil), "DXHR helper selection")
                    let other = try GameProfileCatalog.localMac32Runtime(
                        for: otherBuild, optionIDs: ids, resources: resources)
                    try expect(other == nil, "another DXHR build cannot select the experimental runtime")
                }
            } else {
                try expect(options.isEmpty && cache.isEmpty && panel.isEmpty, "no DXHR options for \(profile.name) on this build")
            }
        }
    }

    static func checkFrameRate() throws {
        let files = FileManager.default
        let home = files.temporaryDirectory.appending(path: UUID().uuidString)
        try files.createDirectory(at: home, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: home) }
        let profile = DeusExHRProfile.steam
        let options = GameProfileCatalog.settings(for: profile, screenSize: nil)
        guard let overlay = options.first(where: { $0.id == DeusExHRProfile.frameRate.id }) else {
            throw LauncherError("Missing frame rate option.")
        }
        try expect(!overlay.selectedByDefault, "the frame rate panel is opt-in")
        let file = home.appending(path: "Library/Application Support/Feral Interactive/\(DeusExHRProfile.feralName)/Preferences Data")
        let path = ["HKEY_CURRENT_USER", "Software", "IndirectX", "Direct3D", "Config"]
        _ = try FeralPreferences.prepare(["ShowPerformanceStats": "1"], keys: path, file: file,
                                         backup: home.appending(path: "seed"), game: profile.name)
        for enabled in [true, false, true] {
            let settings = enabled ? [overlay] : []
            var env = profile.environment
            for setting in settings { env.merge(setting.environment) { _, rhs in rhs } }
            _ = try GameProfileCatalog.prepareIsolatedLaunch(
                for: profile, app: home, home: home, settings: settings, environment: &env, backupDirectory: home)
            try expect(env["MAC32_FRAME_RATE_PANEL"] == (enabled ? "1" : nil) && env["MAC32_NESTED_CGL"] == nil,
                       "only the panel follows the display setting")
            let (_, xml) = try FeralPreferences.read(file, game: profile.name)
            let key = FeralPreferences.registryKey(["HKEY_CURRENT_USER", "Software", "IndirectX", "Direct3D", "Config"],
                                                   in: xml.rootElement()!)
            let entries = try key?.nodes(forXPath: "value[@name='ShowPerformanceStats' and @type='integer']")
            try expect(entries?.count == 1 && entries?.first?.stringValue == "0",
                       "the old in-game frame display stays disabled when upgrading and toggling")
        }
    }

    static func checkAmnesiaDisplay(_ app: URL, profile: GameProfile) throws {
        let files = FileManager.default
        let home = files.temporaryDirectory.appending(path: UUID().uuidString)
        try files.createDirectory(at: home, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: home) }
        guard let desktop = CGDisplayCopyDisplayMode(CGMainDisplayID()) else {
            throw LauncherError("Amnesia display check needs a desktop.")
        }
        var environment = [String: String]()
        func prepare(_ settings: [GameSetting]) throws -> SettingsChange {
            GameProfileCatalog.configureDisplay(for: profile, windowed: GameSetting.isWindowed(settings),
                                                environment: &environment)
            guard let change = try GameProfileCatalog.prepareIsolatedLaunch(
                for: profile, app: app, home: home, settings: settings,
                environment: &environment, backupDirectory: home
            ) else { throw LauncherError("Expected an Amnesia display mode change.") }
            return change
        }
        let full = try prepare([])
        let first = String(decoding: full.updated, as: UTF8.self)
        try expect(first.contains("Width=\"\(desktop.width)\"") && first.contains("Height=\"\(desktop.height)\"")
                   && first.contains("FullScreen=\"false\"") && environment["MAC32_SDL_DESKTOP_WINDOW"] == "1",
                   "Amnesia uses a borderless window at desktop dimensions")
        let window = try prepare([.windowed])
        let second = String(decoding: window.updated, as: UTF8.self)
        try expect(second.contains("FullScreen=\"false\"") && !second.contains("Height=\"\(desktop.height)\"")
                   && environment["MAC32_SDL_DESKTOP_WINDOW"] == nil,
                   "Amnesia leaves room for the title bar")
        let again = try prepare([])
        try expect(again.updated == full.updated, "Amnesia can return to fullscreen")
        let options = GameProfileCatalog.settings(for: profile, screenSize: nil)
        guard let skip = options.first(where: { $0.id == "skip-videos" }), !skip.selectedByDefault else {
            throw LauncherError("Amnesia’s intro skip should be optional.")
        }
        let skipped = try prepare([skip])
        let intro = String(decoding: skipped.updated, as: UTF8.self)
        try expect(intro.contains(#"ShowPreMenu="false""#) && intro.contains(#"ShowMenu="true""#),
                   "Amnesia skips the intro but keeps the menu")
        let restored = try prepare([.windowed])
        let restoredText = String(decoding: restored.updated, as: UTF8.self)
        try expect(restoredText.contains(#"ShowPreMenu="true""#) &&
                   !restoredText.contains(#"ShowPreMenu="false""#) && restored.original == skipped.updated,
                   "Amnesia restores the intro together with the window change")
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

    static func checkDirt3Settings(_ identity: GameIdentity, profile: GameProfile, source: URL) throws {
        let files = FileManager.default
        let directory = files.temporaryDirectory.appending(path: "mac32-dirt3-smoke-\(UUID().uuidString)")
        try files.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: directory) }
        let settingsFile = directory.appending(path: "Preferences Data")
        let size = CGSize(width: 1512, height: 982)
        let missing = Dirt3Profile.settings(screenSize: size, settingsDirectory: directory)
        guard let cleanPreset = missing.first(where: { $0.id == "recommended" }),
              cleanPreset.unavailableReason == nil,
              let creation = try cleanPreset.apply(directory) else {
            throw LauncherError("Smoke check failed: DiRT 3 preset must create preferences on a clean profile")
        }
        let fresh = try XMLDocument(contentsOf: settingsFile)
        let startupRule = try fresh.nodes(forXPath: "//value[@name='SeenSpecificationAlertUUIDSettingsClass1GB']")
        try expect(startupRule.count == 1 && startupRule.first?.stringValue == "1",
                   "the clean DiRT 3 profile keeps its explicit preset through startup auto-detection")
        try expect(creation.original == nil, "the clean DiRT 3 profile has no previous settings")
        try SettingsChange.restore([creation])
        try expect(!files.fileExists(atPath: settingsFile.path), "DiRT 3 rollback removes newly created preferences")

        let xml = try XMLDocument(contentsOf: source, options: [.nodeLoadExternalEntitiesNever, .nodePreserveAll])
        let settingsPath = "//key[@name='DiRT 3 Complete Edition']/key[@name='Setup']/value"
        let originalValues = ["ScreenW": "1280", "ScreenH": "720", "FullScreen": "1", "vehicles": "low", "shadows": "high"]
        for (name, value) in originalValues {
            try xml.nodes(forXPath: "\(settingsPath)[@name='\(name)']").first?.stringValue = value
        }
        let original = xml.xmlData(options: [.nodePreserveAll])
        try original.write(to: settingsFile)

        let options = Dirt3Profile.settings(screenSize: size, settingsDirectory: directory)
        let offered = GameProfileCatalog.settings(for: profile, screenSize: size)
        try expect(([GameSetting.windowed] + options + [Dirt3Profile.localSaves]).map(\.label) == offered.map(\.label) &&
                   offered.filter(\.selectedByDefault).map(\.id) == ["skip-videos"],
                   "catalog supplies the DiRT 3 controls with only video skip initially checked")
        let wrongSize = Dirt3Profile.settings(screenSize: CGSize(width: 1280, height: 720), settingsDirectory: directory)
        try expect(wrongSize.first(where: { $0.id == "recommended" })?.unavailableReason != nil,
                   "the Retina preset is disabled at a different desktop size")

        let log = directory.appending(path: "session.log")
        try Data().write(to: log)
        let missingHelper = PreparedGame(executable: directory.appending(path: "missing-helper"),
                                         app: identity.app, profile: profile, log: log)
        do {
            _ = try missingHelper.start(settings: options) { _ in }
            throw LauncherError("Smoke check failed: missing DiRT 3 helper launched")
        } catch let error as CocoaError {
            try expect(error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile,
                       "the failure was the missing helper")
        }
        let backup = directory.appending(path: "dirt3-preferences.before.xml")
        let restored = try Data(contentsOf: settingsFile)
        let savedBackup = try Data(contentsOf: backup)
        try expect(restored == original && savedBackup == original, "DiRT 3 launch failure rolls back byte for byte")
        try files.removeItem(at: backup)

        let helper = directory.appending(path: "environment-probe")
        try Data("""
            #!/bin/sh
            printf 'DiRT 3 launch environment: %s %s %s %s %s %s\\n' \\
                "$SteamAppId" "$SteamGameId" "$MAC32_DIRT3_DIRECT" "$MAC32_DIRT3_SKIP_STARTUP_VIDEOS" \\
                "$MAC32_DIRT3_WINDOW_MODE" "$MAC32_DIRT3_ADAPTIVE_TRIGGERS"
            """.utf8).write(to: helper)
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: helper.path)
        let game = PreparedGame(executable: helper, app: identity.app, profile: profile, log: log)
        let process = try game.start(settings: options) { _ in }
        process.waitUntilExit()
        let result = try String(contentsOf: log, encoding: .utf8)
        try expect(process.terminationStatus == 0 && result.contains("DiRT 3 launch environment: 321040 321040 1 1 fullscreen 1"),
                   "the Retina preset preserves the default fullscreen choice")
        let windowed = try game.start(settings: [.windowed] + options) { _ in }
        windowed.waitUntilExit()
        try expect(windowed.terminationStatus == 0 &&
                   (try String(contentsOf: log, encoding: .utf8)).contains("DiRT 3 launch environment: 321040 321040 1 1 windowed 1"),
                   "the checked window setting takes priority over the Retina preset")

        let updated = try XMLDocument(contentsOf: settingsFile)
        let expected = ["ScreenW": "1512", "ScreenH": "982", "FullScreen": "1", "vehicles": "medium", "shadows": "low",
                        "skidmarks": "off", "SeenSpecificationAlertUUIDSettingsClass1GB": "1"]
        for (name, value) in expected {
            let entries = try updated.nodes(forXPath: "\(settingsPath)[@name='\(name)']")
            try expect(entries.count == 1 && entries.first?.stringValue == value, "DiRT 3 preference \(name)")
        }
        let aa = try updated.nodes(forXPath: "//value[@name='FSAALevel']")
        try expect(aa.count == 1 && aa.first?.stringValue == "0", "the DiRT 3 Retina preset uses MSAA off")
        let languagePath = "\(settingsPath)[@name='Language']"
        let language = try updated.nodes(forXPath: languagePath).first?.stringValue
        let originalLanguage = try xml.nodes(forXPath: languagePath).first?.stringValue
        try expect(language == originalLanguage, "DiRT 3 language is retained")
        let repeated = try options.first(where: { $0.id == "recommended" })?.apply(directory)
        try expect(repeated == nil, "reapplying the DiRT 3 preset needs no write")
        print("Matched DiRT 3 Steam 321040 (92701.18470.3); clean profile, Play options and launch-failure rollback passed.")
        print("Preset: 1512 × 982; shadows Low; Distant Vehicles Medium; MSAA off.")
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
        let retinaSize = CGSize(width: 1512, height: 982)
        let uninitialized = GridSettings.options(screenSize: retinaSize, settingsDirectory: directory)
        try expect(uninitialized.count == 1 && uninitialized[0].unavailableReason != nil,
                   "only the Retina preset requires an initialized GRID 2 profile")
        try original.write(to: file)
        let unavailable = GridSettings.options(screenSize: nil, settingsDirectory: directory)
        try expect(unavailable.first(where: { $0.id == "recommended" })?.unavailableReason != nil,
                   "the preset is disabled when the display is not qualified")
        let options = GridSettings.options(screenSize: retinaSize, settingsDirectory: directory)
        try expect(options.map(\.id) == ["recommended"] &&
                   options.allSatisfy { $0.unavailableReason == nil } &&
                   options.filter(\.selectedByDefault).isEmpty,
                   "the initialized profile offers a separate optional Retina preset")
        guard let change = try options[0].apply(directory) else {
            throw LauncherError("Smoke check failed: GRID 2 preset did not change the profile")
        }
        let backup = try Data(contentsOf: directory.appending(path: "grid2-preferences.before.xml"))
        try expect(backup == original, "original GRID 2 preferences backed up byte for byte")
        let xml = try XMLDocument(contentsOf: file)
        for (name, value) in [
            "ScreenW": "1512", "ScreenH": "982", "FullScreen": "0", "FSAALevel": "2",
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
