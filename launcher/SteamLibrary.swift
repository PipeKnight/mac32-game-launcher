import Foundation

// Steam library/manifest discovery adapted from MacLauncher
// (src/core/steam-installed-games.js, MIT; see LICENSE-MacLauncher.txt).
enum SteamLibrary {
    struct Game: Identifiable, Sendable {
        let appID: String
        let name: String
        let app: URL
        let build: String?
        var showParent = false

        var id: URL { app }
        var selectionLabel: String {
            let parent = showParent ? app.deletingLastPathComponent().lastPathComponent + "/" : ""
            return "Steam \(appID) · \(parent)\(app.lastPathComponent)"
        }
    }

    static func installedMacGames(
        at steamRoot: URL = FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Application Support/Steam"),
        appID: String? = nil
    ) -> [Game] {
        let libraryList = read(steamRoot.appending(path: "steamapps/libraryfolders.vdf"))?["libraryfolders"]?.fields
        let external = (libraryList ?? [:]).compactMap { key, folder -> URL? in
            guard !key.isEmpty, key.utf8.allSatisfy({ (48...57).contains($0) }),
                  let path = folder.fields?["path"]?.text ?? folder.text,
                  path.hasPrefix("/") else { return nil }
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        let libraries = Set(([steamRoot] + external).map { $0.standardizedFileURL.resolvingSymlinksInPath() })
        let games = libraries.flatMap { scan($0, appID: appID) }
        return Dictionary(grouping: games, by: \.id).values.compactMap(\.first).sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.app.path < $1.app.path : order == .orderedAscending
        }
    }

    private static func scan(_ library: URL, appID: String?) -> [Game] {
        let steamapps = library.appending(path: "steamapps").resolvingSymlinksInPath()
        let common = steamapps.appending(path: "common").resolvingSymlinksInPath()
        let manifests = appID.map { [steamapps.appending(path: "appmanifest_\($0).acf")] } ?? directory(steamapps)
        return manifests.flatMap { manifest -> [Game] in
            let filename = manifest.lastPathComponent
            guard filename.hasPrefix("appmanifest_"), filename.hasSuffix(".acf"),
                  let state = read(manifest)?["appstate"]?.fields,
                  let id = state["appid"]?.text, !id.isEmpty, id.utf8.allSatisfy({ (48...57).contains($0) }),
                  filename == "appmanifest_\(id).acf",
                  let folder = state["installdir"]?.text, !folder.isEmpty,
                  folder != ".", folder != "..", !folder.contains("/"), !folder.contains("\\") else { return [] }
            let install = common.appending(path: folder).resolvingSymlinksInPath()
            guard install.deletingLastPathComponent().path == common.path else { return [] }
            let name = state["name"]?.text ?? folder
            if let data = GameProfileCatalog.dataGameSelection(in: install, steamID: id) {
                return [Game(appID: id, name: name, app: data, build: state["buildid"]?.text)]
            }
            let bundles = apps(in: install, below: install, depth: 2)
            let byFilename = Dictionary(grouping: bundles, by: \.lastPathComponent)
            return bundles.map { app in
                // A game may ship two identically named apps in different folders.
                Game(appID: id, name: name, app: app, build: state["buildid"]?.text,
                     showParent: (byFilename[app.lastPathComponent]?.count ?? 0) > 1)
            }
        }
    }

    private static func apps(in folder: URL, below root: URL, depth: Int) -> [URL] {
        if folder.pathExtension.lowercased() == "app" {
            return FileManager.default.isReadableFile(atPath: folder.appending(path: "Contents/Info.plist").path)
                ? [folder] : []
        }
        guard depth > 0 else { return [] }
        return directory(folder).flatMap { entry -> [URL] in
            guard let metadata = try? entry.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                  metadata.isDirectory == true, metadata.isSymbolicLink != true else { return [] }
            let child = entry.resolvingSymlinksInPath()
            guard child.path.hasPrefix(root.path + "/") else { return [] }
            return apps(in: child, below: root, depth: depth - 1)
        }
    }

    private static func directory(_ url: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(
            at: url, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: .skipsHiddenFiles
        )) ?? []
    }

    private static func read(_ file: URL) -> [String: Value]? {
        let limit = 4 * 1024 * 1024
        guard let metadata = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              metadata.isRegularFile == true, metadata.isSymbolicLink != true,
              let size = metadata.fileSize, size <= limit,
              let input = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? input.close() }
        guard let data = try? input.read(upToCount: limit + 1), data.count <= limit else { return nil }
        var parser = KeyValues(bytes: Array(data))
        return parser.object()
    }

    private indirect enum Value {
        case textValue(String)
        case object([String: Value])

        var text: String? { if case let .textValue(text) = self { text } else { nil } }
        var fields: [String: Value]? { if case let .object(fields) = self { fields } else { nil } }
    }

    private struct KeyValues {
        let bytes: [UInt8]
        var index = 0

        var current: UInt8? { index < bytes.count ? bytes[index] : nil }

        mutating func object(depth: Int = 0) -> [String: Value]? {
            guard depth <= 32 else { return nil }
            if depth == 0, bytes.starts(with: [0xef, 0xbb, 0xbf]) { index = 3 }
            var result: [String: Value] = [:]
            skipWhitespace()
            while let byte = current {
                if byte == 125 {
                    index += 1
                    return depth > 0 ? result : nil
                }
                guard let key = token() else { return nil }
                skipWhitespace()
                if current == 123 {
                    index += 1
                    guard let fields = object(depth: depth + 1) else { return nil }
                    result[key.lowercased()] = .object(fields)
                } else {
                    guard let value = token() else { return nil }
                    result[key.lowercased()] = .textValue(value)
                }
                skipWhitespace()
            }
            return depth == 0 ? result : nil
        }

        mutating func skipWhitespace() {
            while let byte = current {
                if byte <= 32 {
                    index += 1
                } else if byte == 47, index + 1 < bytes.count, bytes[index + 1] == 47 {
                    while let commentByte = current, commentByte != 10 { index += 1 }
                } else {
                    return
                }
            }
        }

        mutating func token() -> String? {
            if current == 34 {
                index += 1
                var result: [UInt8] = []
                while let byte = current {
                    index += 1
                    if byte == 34 { return String(bytes: result, encoding: .utf8) }
                    if byte == 92, let escaped = current, escaped == 34 || escaped == 92 {
                        index += 1
                        result.append(escaped)
                    } else {
                        result.append(byte)
                    }
                }
                return nil
            }
            let start = index
            while let byte = current, byte > 32, byte != 123, byte != 125, byte != 34 { index += 1 }
            return index > start ? String(bytes: bytes[start..<index], encoding: .utf8) : nil
        }
    }
}
