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
    var applyGridSettings = false
    var applyRecommendedSettings = false
    var busy = false
    private var process: Process?

    private let logs = FileManager.default.homeDirectoryForCurrentUser
        .appending(path: "Library/Logs/Mac32 Game Launcher", directoryHint: .isDirectory)

    var canApplyGridSettings: Bool {
        profile?.offersTessellationFix == true && FileManager.default.fileExists(atPath: GridSettings.file.path)
    }

    var canApplyRecommendedSettings: Bool {
        guard profile?.offersTessellationFix == true, let screen = NSScreen.main else { return false }
        return screen.frame.size == NSSize(width: GridSettings.recommendedWidth, height: GridSettings.recommendedHeight)
            && FileManager.default.fileExists(atPath: GridSettings.preferences.path)
    }

    func chooseGame() {
        guard !busy else { return }
        let panel = NSOpenPanel()
        panel.title = "Choose a Mac Game"
        panel.message = "Select a game’s .app in its original installation."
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
        applyGridSettings = false
        applyRecommendedSettings = false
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
                case .success(let profile): self.profile = profile
                case .failure(let error): unsupported = error.localizedDescription
                }
            case .failure(let error):
                unsupported = error.localizedDescription
            }
            status = nil
            busy = false
        }
    }

    func play() {
        guard !busy, let identity, let profile else { return }
        let contents = Bundle.main.bundleURL.appending(path: "Contents")
        let runtime = contents.appending(path: "Helpers/Mac32.app")
        let entitlements = contents.appending(path: "Resources/runtime.entitlements")
        let settings = applyGridSettings && canApplyGridSettings ? GridSettings.file : nil
        let recommended = applyRecommendedSettings && canApplyRecommendedSettings ? GridSettings.preferences : nil
        if applyRecommendedSettings && recommended == nil {
            status = "The GRID 2 preset requires an initialized profile and a 1512 × 982 desktop."
            return
        }
        let logs = self.logs
        busy = true
        status = "Preparing \(profile.name)…"
        Task {
            do {
                let game = try await Task.detached(priority: .userInitiated) {
                    try PreparedGame.prepare(identity, profile: profile, runtime: runtime,
                                             entitlements: entitlements, logs: logs)
                }.value
                lastLog = game.log
                process = try game.start(settingsFile: settings, recommendedGridPreferences: recommended) { [weak self] result in
                    Task { @MainActor in
                        self?.status = result
                        self?.process = nil
                        self?.busy = false
                    }
                }
                status = "\(profile.name) is running."
            } catch {
                busy = false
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
}

private struct LauncherView: View {
    @Bindable var model: LauncherModel
    @State private var dropHighlighted = false
    @State private var showingSupportedGames = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Mac32 Game Launcher").font(.largeTitle.weight(.semibold))
                Text("Play verified 32-bit Mac games on Apple silicon.")
                    .foregroundStyle(.secondary)
            }
            dropZone
            if let profile = model.profile {
                gameCard(profile)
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
                Button("Show Logs", action: model.showLogs)
            }
        }
        .padding(24)
        .sheet(isPresented: $showingSupportedGames) {
            SupportedGamesView()
        }
    }

    private var dropZone: some View {
        VStack(spacing: 10) {
            Label("Drop a Mac game here", systemImage: "arrow.down.app")
                .font(.headline)
            Button("Choose Game…", action: model.chooseGame)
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
            Label(profile.name, systemImage: "checkmark.circle.fill")
                .font(.title3.bold()).foregroundStyle(.green)
            Text("\(profile.editionLabel) · mac32 via Rosetta").font(.subheadline)
            Text(profile.playtest).foregroundStyle(.secondary)
            Divider()
            Text("Recommended settings").font(.headline)
            Text(profile.recommendedSettings).fixedSize(horizontal: false, vertical: true)
            if profile.offersTessellationFix {
                Toggle("Apply recommended settings", isOn: $model.applyRecommendedSettings)
                    .disabled(model.busy || !model.canApplyRecommendedSettings)
                if !model.canApplyRecommendedSettings {
                    Text("The Retina preset requires a 1512 × 982 desktop and an existing GRID 2 profile.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if model.canApplyGridSettings {
                Toggle("Apply the Cloth and Water fix before launch", isOn: $model.applyGridSettings)
                    .disabled(model.busy)
            }
            HStack {
                Text("Keep Steam open and signed in.").foregroundStyle(.secondary)
                Spacer()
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
                if let edition = identity.originalGridEdition {
                    Text(edition.rawValue).font(.headline)
                }
                Text("\(identity.bundleID) · \(identity.version) (\(identity.build)) · \(identity.architectureLabel)")
                    .textSelection(.enabled)
            }
            Text(reason).foregroundStyle(.secondary)
            Link("Create GitHub Issue…", destination: GameIdentity.issueURL(for: model.identity))
        }
    }
}

private struct SupportedGamesView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Supported Games").font(.title2.bold())
            Text("Choose the original Mac installation for one of these editions.")
                .foregroundStyle(.secondary)
            List(GameProfile.supported, id: \.helperID) { profile in
                VStack(alignment: .leading, spacing: 4) {
                    Text(profile.name).font(.headline)
                    Text(profile.editionLabel).foregroundStyle(.secondary)
                    Text(profile.playtest).font(.callout)
                }
                .padding(.vertical, 4)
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
