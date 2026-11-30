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
            let process = try game.start(settingsFile: nil) { result in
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
                print("Matched \(profile.name) (\(profile.steamID))")
            }
            print("Smoke checks passed.")
        }
    }

    static func rejectsModifiedBuild(_ identity: GameIdentity) -> Bool {
        let differentBuild = GameIdentity(
            app: identity.app, bundleID: identity.bundleID, version: identity.version,
            build: identity.build + ".different", executable: identity.executable,
            architectures: identity.architectures, sha256: identity.sha256
        )
        return (try? differentBuild.match()) == nil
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
}
