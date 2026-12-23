import Foundation

nonisolated enum TemporaryShareFiles {
    static func directory(in root: URL = .temporaryDirectory) -> URL {
        root.appending(path: "BlackBoxShares", directoryHint: .isDirectory).standardizedFileURL
    }

    /// Called at cold launch before any share or file export can be presented.
    @concurrent
    static func recover(in root: URL = .temporaryDirectory) async throws {
        do {
            try FileManager.default.removeItem(at: directory(in: root))
        } catch CocoaError.fileNoSuchFile {
            return
        }
    }
}
