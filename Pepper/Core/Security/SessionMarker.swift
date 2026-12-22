import Foundation

// Google manages the credentials. Only this empty, non-backed-up file enables restoration.
struct SessionMarker {
    var url = URL.applicationSupportDirectory.appending(path: "pepper-session")
    var exists: Bool { FileManager.default.fileExists(atPath: url.path) }

    func save() throws {
        var file = url
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: file, options: .atomic)
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try file.setResourceValues(flags)
    }

    func clear() { try? FileManager.default.removeItem(at: url) }
}
