import Foundation
import PixelCapCore

struct Stores {
    let folder: URL

    static let standard = Stores(folder: URL.applicationSupportDirectory.appending(path: "PixelCap", directoryHint: .isDirectory))

    private var settingsURL: URL { folder.appending(path: "settings.json") }
    private var historyURL: URL { folder.appending(path: "history.json") }

    var isFirstRun: Bool { !FileManager.default.fileExists(atPath: settingsURL.path) }

    func loadSettings() -> Settings { Settings.load(from: try? Data(contentsOf: settingsURL)) }
    func loadHistory() -> UsageHistory { UsageHistory.load(from: try? Data(contentsOf: historyURL)) }
    func save(_ settings: Settings) throws { try write(settings, to: settingsURL) }
    func save(_ history: UsageHistory) throws { try write(history, to: historyURL) }

    private func write(_ value: some Encodable, to url: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(value).write(to: url, options: .atomic)
    }
}
