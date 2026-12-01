import Foundation

// Adapted from MacLauncher's mac32/runtime/payload.js (MIT, fc6ef8b).
// The signed helper keeps the runtime executable and its guest libraries together.
struct RuntimePayload: Decodable {
    struct File: Decodable {
        let relativePath: String
        let bytes: Int
        let sha256: String
    }

    static let required = [
        "Contents/MacOS/mac32",
        "Contents/MacOS/guest/libmac32rt.dylib",
        "Contents/MacOS/guest/libmac32cxx.dylib",
        "Contents/MacOS/guest/libmac32cxx2.dylib",
        "Contents/MacOS/guest/libmac32ios.dylib",
    ]

    let schemaVersion: Int
    let revision: String
    let files: [File]

    static func verify(in app: URL, manifest: URL) throws -> Self {
        let root = app.resolvingSymlinksInPath()
        guard let data = try? Data(contentsOf: manifest),
              let payload = try? JSONDecoder().decode(Self.self, from: data),
              payload.schemaVersion == 1, payload.revision.count == 40,
              payload.revision.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }),
              payload.files.map(\.relativePath) == required else {
            throw LauncherError("The bundled mac32 runtime version record is missing or invalid.")
        }
        for (index, record) in payload.files.enumerated() {
            let file = root.appending(path: record.relativePath)
            let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard file.resolvingSymlinksInPath().path == file.path,
                  values?.isRegularFile == true, record.bytes > 0, values?.fileSize == record.bytes,
                  (try? GameIdentity.hash(file)) == record.sha256,
                  GameIdentity.architectures(of: file).contains(index == 0 ? "x86_64" : "i386") else {
                throw LauncherError("The bundled mac32 executable and guest libraries don’t match their version record.")
            }
        }
        return payload
    }
}
