import Foundation
import PixelCapCore

struct Stores {
    enum Limit {
        static let settings = 64 * 1024
        static let history = 2 * 1024 * 1024
    }

    let folder: URL

    static let standard = Stores(folder: URL.applicationSupportDirectory.appending(path: "PixelCap", directoryHint: .isDirectory))

    private var settingsURL: URL { folder.appending(path: "settings.json") }
    private var historyURL: URL { folder.appending(path: "history.json") }

    var isFirstRun: Bool { !FileManager.default.fileExists(atPath: settingsURL.path) }

    func loadSettings() -> Settings { Settings.load(from: read(settingsURL, limit: Limit.settings)) }
    func loadHistory() -> UsageHistory { UsageHistory.load(from: read(historyURL, limit: Limit.history)) }
    func save(_ settings: Settings) throws { try write(settings, to: settingsURL) }
    func save(_ history: UsageHistory) throws { try write(history, to: historyURL) }

    private func read(_ url: URL, limit: Int) -> Data? {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var info = stat()
        guard fstat(fd, &info) == 0,
              (info.st_mode & S_IFMT) == S_IFREG,
              info.st_size >= 0, info.st_size <= off_t(limit),
              let data = try? handle.read(upToCount: limit + 1),
              data.count <= limit
        else { return nil }
        return data
    }

    private func write(_ value: some Encodable, to url: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(value).write(to: url, options: .atomic)
    }
}
