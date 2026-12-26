import AppKit
import SwiftUI
import UniformTypeIdentifiers

@main
struct Mac32GameLauncher: App {
    @State private var launcher = LauncherModel()

    var body: some Scene {
        Window("Mac32 Game Launcher", id: "launcher") {
            LauncherView(model: launcher)
                .frame(minWidth: 540, idealWidth: 590, minHeight: 420)
        }
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Choose Game…", action: launcher.chooseGame)
                    .keyboardShortcut("o", modifiers: .command)
                    .disabled(launcher.busy)
            }
        }
    }
}

@MainActor
@Observable
final class LauncherModel {
    var identity: GameIdentity?
    var profile: GameProfile?
    var unsupported: String?
    var status: String?
    var lastLog: URL?
    var sessionReport: String?
    var preparedCopy: URL?
    var selectedSettings: Set<String> = []
    var busy = false
    var checkingForUpdates = false
    var updateResult: LauncherUpdates.Result?
    var updateError: String?
    var showingUpdateResult = false
    var desktopSize: CGSize? = NSScreen.screens.first?.frame.size
    private var process: Process?

    private let logs = FileManager.default.homeDirectoryForCurrentUser
        .appending(path: "Library/Logs/Mac32 Game Launcher", directoryHint: .isDirectory)

    var settings: [GameSetting] {
        guard let profile else { return [] }
        return GameProfileCatalog.settings(for: profile, screenSize: desktopSize)
    }

    func chooseGame() {
        guard !busy else { return }
        let panel = NSOpenPanel()
        panel.title = "Choose a Mac Game"
        panel.message = "Select the original game’s .app. For Valve games, use Installed Steam Games or choose liblist.gam (GoldSrc) or cstrike/gameinfo.txt (Source)."
        panel.prompt = "Choose Game"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.treatsFilePackagesAsDirectories = false
        let steamLibrary = FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Application Support/Steam/steamapps/common", directoryHint: .isDirectory)
        if FileManager.default.fileExists(atPath: steamLibrary.path) {
            panel.directoryURL = steamLibrary
        }
        let completed: (NSApplication.ModalResponse) -> Void = { response in
            panel.orderOut(nil)
            guard response == .OK, let url = panel.url else { return }
            self.inspect(url)
        }
        if let window = NSApp.keyWindow {
            panel.beginSheetModal(for: window, completionHandler: completed)
        } else {
            panel.begin(completionHandler: completed)
        }
    }

    func inspect(_ url: URL) {
        guard !busy else { return }
        busy = true
        identity = nil
        profile = nil
        unsupported = nil
        preparedCopy = nil
        selectedSettings = []
        sessionReport = nil
        status = "Identifying game…"
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                Result { try GameIdentity.read(url) }
            }.value
            switch result {
            case .success(let identity):
                self.identity = identity
                let match = await Task.detached(priority: .userInitiated) {
                    Result { try identity.match() }
                }.value
                switch match {
                case .success(let profile):
                    self.profile = profile
                    selectedSettings = Set(settings.filter { $0.selectedByDefault && $0.unavailableReason == nil }.map(\.id))
                case .failure(let error): unsupported = error.localizedDescription
                }
            case .failure(let error):
                unsupported = error.localizedDescription
            }
            status = nil
            busy = false
        }
    }

    func prepareRosettaCopy() {
        guard !busy, let identity, let preparation = identity.edition?.preparation else { return }
        if preparation.inputKind == .compatibilityLoader {
            choosePreparationDestination(preparation, identity: identity, input: nil)
            return
        }
        let input = NSOpenPanel()
        input.title = preparation.inputTitle
        input.prompt = "Choose Unity"
        input.allowedContentTypes = [.applicationBundle, .diskImage]
        input.begin { response in
            input.orderOut(nil)
            guard response == .OK, let source = input.url else { return }
            self.choosePreparationDestination(preparation, identity: identity, input: source)
        }
    }

    private func choosePreparationDestination(_ preparation: GamePreparation, identity: GameIdentity, input: URL?) {
        let destination = NSOpenPanel()
        destination.title = "Choose a folder for the separate game copy"
        destination.prompt = "Prepare Copy"
        destination.canChooseFiles = false
        destination.canChooseDirectories = true
        destination.canCreateDirectories = true
        destination.begin { response in
            destination.orderOut(nil)
            guard response == .OK, let folder = destination.url else { return }
            self.prepare(preparation, identity: identity, input: input, destination: folder)
        }
    }

    private func prepare(_ preparation: GamePreparation, identity: GameIdentity, input: URL?, destination: URL) {
        guard !busy, self.identity?.app == identity.app else { return }
        let resources = Bundle.main.bundleURL.appending(path: "Contents/Resources")
        let log = logs.appending(path: "\(preparation.resourceDirectory)-\(UUID().uuidString)/preparation.log")
        busy = true
        status = "Preparing a separate game copy…"
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                Result { try preparation.prepare(selection: identity, input: input, destination: destination,
                                                 resources: resources, log: log) }
            }.value
            if FileManager.default.fileExists(atPath: log.path) { lastLog = log }
            switch result {
            case .success(let copy):
                preparedCopy = copy
                status = "The game copy is ready."
            case .failure(let error):
                status = error.localizedDescription
            }
            busy = false
        }
    }

    func play() {
        guard !busy, let identity, let profile else { return }
        let contents = Bundle.main.bundleURL.appending(path: "Contents")
        let runtime = contents.appending(path: "Helpers/Mac32.app")
        let entitlements = contents.appending(path: "Resources/runtime.entitlements")
        let enabledSettings = settings.filter { selectedSettings.contains($0.id) }
        let optionIDs = Set(enabledSettings.map(\.id))
        if let reason = enabledSettings.compactMap(\.unavailableReason).first {
            status = reason
            return
        }
        let logs = self.logs
        sessionReport = nil
        // Inspired by Jayson Virissimo's DXHR report. Share only known launch
        // facts: arbitrary game output may include paths, account IDs or keys.
        let options = enabledSettings.map(\.label).joined(separator: ", ")
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        let summary = """
        Mac32 Game Launcher \(version) (\(build))
        macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)
        Game: \(profile.name) · \(profile.editionLabel)
        Runtime: \(profile.runtime.launchLabel)
        Display: \(GameSetting.isWindowed(enabledSettings) ? "Windowed" : "Fullscreen")
        Checked options: \(options.isEmpty ? "None" : options)
        """
        busy = true
        status = "Preparing \(profile.name)…"
        Task {
            do {
                let game = try await Task.detached(priority: .userInitiated) {
                    try PreparedGame.prepare(identity, profile: profile, runtime: runtime,
                                             entitlements: entitlements, logs: logs, optionIDs: optionIDs)
                }.value
                lastLog = game.log
                process = try game.start(settings: enabledSettings) { [weak self] result in
                    Task { @MainActor in
                        self?.status = result
                        self?.sessionReport = summary + "\nResult: " + result
                        self?.process = nil
                        self?.busy = false
                    }
                }
                status = "\(profile.name) is running."
            } catch {
                busy = false
                sessionReport = summary + "\nResult: Couldn’t start the game."
                status = "Couldn’t start the game: \(error.localizedDescription)"
            }
        }
    }

    func showLogs() {
        if let lastLog {
            NSWorkspace.shared.activateFileViewerSelecting([lastLog])
        } else if FileManager.default.fileExists(atPath: logs.path) {
            NSWorkspace.shared.open(logs)
        }
    }

    func checkForUpdates() {
        guard !checkingForUpdates else { return }
        checkingForUpdates = true
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                Result { try LauncherUpdates.check(currentVersion: version) }
            }.value
            switch result {
            case .success(let update):
                updateResult = update
                updateError = nil
            case .failure(let error):
                updateResult = nil
                updateError = error.localizedDescription
            }
            checkingForUpdates = false
            showingUpdateResult = true
        }
    }
}

private struct LauncherView: View {
    @Bindable var model: LauncherModel
    @State private var dropHighlighted = false
    @State private var showingSupportedGames = false
    @State private var showingSteamGames = false
    @State private var showingReport = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Mac32 Game Launcher").font(.largeTitle.weight(.semibold))
                Text("Play verified legacy Mac games on Apple silicon.")
                    .foregroundStyle(.secondary)
            }
            dropZone
            if let profile = model.profile {
                gameCard(profile)
                if let edition = model.identity?.edition, let preparation = edition.preparation {
                    DisclosureGroup("32-bit Ports compatibility copy") {
                        preparationCard(edition, preparation)
                    }
                }
            } else if let edition = model.identity?.edition, let preparation = edition.preparation,
                      preparation.inputKind == .unity {
                preparationCard(edition, preparation)
            } else if let unsupported = model.unsupported {
                unsupportedCard(unsupported)
            }
            Spacer(minLength: 0)
            if let status = model.status {
                Text(status).foregroundStyle(.secondary).textSelection(.enabled)
            }
            HStack {
                Button("Supported Games…") { showingSupportedGames = true }
                Spacer()
                Button(model.checkingForUpdates ? "Checking for Updates…" : "Check for Updates",
                       action: model.checkForUpdates)
                    .disabled(model.checkingForUpdates)
                Button("Show Logs", action: model.showLogs)
            }
        }
        .padding(24)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            model.desktopSize = NSScreen.screens.first?.frame.size
        }
        .sheet(isPresented: $showingSupportedGames) {
            SupportedGamesView()
        }
        .sheet(isPresented: $showingSteamGames) {
            SteamGamesView(select: model.inspect)
        }
        .sheet(isPresented: $showingReport) {
            VStack(alignment: .leading, spacing: 16) {
                Text("Session Report").font(.title2.bold())
                Text("Select and copy these details for a bug report. The game log stays on your Mac.")
                Text(model.sessionReport ?? "").font(.body.monospaced()).textSelection(.enabled)
                Button("Done") { showingReport = false }.keyboardShortcut(.defaultAction)
            }
            .padding(24)
            .frame(width: 520, alignment: .leading)
        }
        .alert("Launcher Updates", isPresented: $model.showingUpdateResult) {
            if case .available(let release) = model.updateResult {
                Button("Open Release") { NSWorkspace.shared.open(release.url) }
                Button("Later", role: .cancel) {}
            } else {
                Button("OK", role: .cancel) {}
            }
        } message: {
            Text(model.updateError ?? model.updateResult?.message ?? "")
        }
    }

    private var dropZone: some View {
        VStack(spacing: 10) {
            Label("Drop a Mac game here", systemImage: "arrow.down.app")
                .font(.headline)
            HStack {
                Button("Choose Game…", action: model.chooseGame)
                Button("Installed Steam Games…") { showingSteamGames = true }
            }
            .disabled(model.busy)
        }
        .frame(maxWidth: .infinity)
        .padding(18)
        .background(dropHighlighted ? Color.accentColor.opacity(0.14) : Color.secondary.opacity(0.07),
                    in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(dropHighlighted ? Color.accentColor : Color.secondary.opacity(0.45),
                              style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
        }
        .onDrop(of: [.fileURL], isTargeted: $dropHighlighted) { providers in
            guard !model.busy, providers.count == 1, let provider = providers.first else { return false }
            _ = provider.loadDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier) { data, _ in
                guard let data, let url = URL(dataRepresentation: data, relativeTo: nil), url.isFileURL else { return }
                Task { @MainActor in model.inspect(url) }
            }
            return true
        }
    }

    private func gameCard(_ profile: GameProfile) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(profile.name, systemImage: profile.experimental ? "flask" : "checkmark.circle.fill")
                .font(.title3.bold()).foregroundStyle(profile.experimental ? Color.orange : Color.green)
            Text("\(profile.editionLabel) · \(profile.experimental ? "Experimental · " : "")\(profile.runtime.launchLabel)")
                .font(.subheadline)
            Text(profile.playtest).foregroundStyle(.secondary)
            Divider()
            Text("Recommended settings").font(.headline)
            Text(profile.recommendedSettings).fixedSize(horizontal: false, vertical: true)
            ForEach(model.settings) { setting in
                Toggle(setting.label, isOn: Binding(
                    get: { model.selectedSettings.contains(setting.id) },
                    set: { enabled in
                        if enabled { model.selectedSettings.insert(setting.id) }
                        else { model.selectedSettings.remove(setting.id) }
                    }
                ))
                .disabled(model.busy || setting.unavailableReason != nil)
                if let reason = setting.unavailableReason {
                    Text(reason)
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            HStack {
                if profile.steamID != nil && !profile.isolatedOfflineSaves {
                    Text("Keep Steam open and signed in.").foregroundStyle(.secondary)
                }
                Spacer()
                if model.sessionReport != nil {
                    Button("Session Report…") { showingReport = true }
                }
                Button("Play", action: model.play)
                    .buttonStyle(.borderedProminent)
                    .disabled(model.busy)
            }
        }
    }

    private func unsupportedCard(_ reason: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("This build isn’t supported yet", systemImage: "exclamationmark.circle.fill")
                .font(.title3.bold()).foregroundStyle(.red)
            if let identity = model.identity {
                if let edition = identity.edition {
                    Text(edition.name).font(.headline)
                }
                Text("\(identity.bundleID) · \(identity.version) (\(identity.build)) · \(identity.architectureLabel)")
                    .textSelection(.enabled)
            }
            Text(reason).foregroundStyle(.secondary)
            Link("Create GitHub Issue…", destination: GameIdentity.issueURL(for: model.identity))
        }
    }

    private func preparationCard(_ edition: GameEdition, _ preparation: GamePreparation) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(edition.name, systemImage: "flask")
                .font(.title3.bold())
            Text(preparation.inputKind == .unity ? "Experimental · 64-bit Unity via Rosetta" :
                 "Experimental · 32-bit Ports compatibility loader").font(.subheadline)
            Text(preparation.notes).foregroundStyle(.secondary)
            HStack {
                if let copy = model.preparedCopy {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([copy]) }
                    Spacer()
                    Button(preparation.inputKind == .unity ? "Open Rosetta Copy" : "Open Copy") {
                        NSWorkspace.shared.open(copy)
                    }
                        .buttonStyle(.borderedProminent)
                } else {
                    Link(preparation.inputKind == .unity ? "Download Unity from Unity Technologies" :
                         "About the 32-bit Ports loader", destination: preparation.download)
                    Spacer()
                    Button(preparation.inputKind == .unity ? "Prepare Rosetta Copy…" : "Prepare Copy…",
                           action: model.prepareRosettaCopy)
                        .buttonStyle(.borderedProminent)
                        .disabled(model.busy)
                }
            }
        }
    }
}

private struct SteamGamesView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var games: [SteamLibrary.Game]?
    let select: (URL) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Installed Steam Games").font(.title2.bold())
            if let games {
                if games.isEmpty {
                    Text("No Mac app bundles were found in the Steam libraries.").foregroundStyle(.secondary)
                } else {
                    List(games) { game in
                        Button {
                            dismiss()
                            select(game.app)
                        } label: {
                            HStack {
                                Text(game.name)
                                Spacer()
                                Text("Steam \(game.appID) · \(game.app.lastPathComponent)")
                                    .foregroundStyle(.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .frame(minHeight: 240)
                }
            } else {
                ProgressView("Reading Steam libraries…")
            }
            Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
        }
        .padding(24)
        .frame(minWidth: 560, minHeight: 380)
        .task {
            games = await Task.detached(priority: .userInitiated) { SteamLibrary.installedMacGames() }.value
        }
    }
}

private struct SupportedGamesView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Supported Games").font(.title2.bold())
            Text("Mac games with compatibility fixes or optional improvements.")
                .foregroundStyle(.secondary)
            List(GameProfileCatalog.supported, id: \.helperID) { profile in
                VStack(alignment: .leading, spacing: 2) {
                    Text(profile.name).font(.headline)
                    Text(profile.editionLabel).font(.subheadline).foregroundStyle(.secondary)
                    if let benefit = GameProfileCatalog.improvement(for: profile) {
                        Text("Optional · \(benefit)")
                            .font(.caption).foregroundStyle(.secondary)
                    } else if profile.runtime == .nativeDataEngine {
                        Text("Offline only · Requires a separate native engine")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .listStyle(.bordered)
            HStack {
                Link("Request Another Game…", destination: GameIdentity.issueURL(for: nil))
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 520, height: 410)
    }
}
