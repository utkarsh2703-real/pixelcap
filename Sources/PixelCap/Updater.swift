import Foundation
import PixelCapCore

/// Finds new versions on GitHub and swaps them in. The only code that uses the
/// network; it sends nothing about the owner or the battery.
struct Updater: Sendable {
    enum Failure: Error { case badReply, badSignature, badApp, toolFailed(String) }

    let feed: URL
    let publicKey: String
    let current: AppVersion

    /// Nil when the app wasn't packaged with update details, as in tests.
    static func standard(_ bundle: Bundle = .main) -> Updater? {
        guard let feed = (bundle.object(forInfoDictionaryKey: "PixelCapUpdateFeed") as? String).flatMap(URL.init(string:)),
              let key = bundle.object(forInfoDictionaryKey: "PixelCapUpdateKey") as? String,
              let current = (bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String).flatMap(AppVersion.init)
        else { return nil }
        return Updater(feed: feed, publicKey: key, current: current)
    }

    /// The newest release, if it's newer than this one.
    func check() async throws -> Release? {
        // 404 means nothing has been released yet.
        guard let data = try await fetch(feed, missingIsNil: true) else { return nil }
        guard let release = Release(github: data) else { throw Failure.badReply }
        return release.version > current ? release : nil
    }

    /// Replaces `app` with `release`. Until everything has been checked, and if
    /// anything fails, `app` is left as it was.
    func install(_ release: Release, over app: URL) async throws {
        guard let signature = try await fetch(release.signature), let archive = try await fetch(release.archive) else { throw Failure.badReply }
        guard UpdateSignature.isValid(signature, for: archive, publicKey: publicKey) else { throw Failure.badSignature }

        // On the same disk as the app, so the swap is two quick renames.
        let files = FileManager.default
        let work = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        defer { try? files.removeItem(at: work) }
        let zip = work.appending(path: "update.zip"), unpacked = work.appending(path: "new"), old = work.appending(path: "old.app")
        try archive.write(to: zip)
        try run("/usr/bin/ditto", "-x", "-k", zip.path, unpacked.path)

        // The signed app must say it's the promised version, so an old release
        // can't be passed off as a new one.
        let new = unpacked.appending(path: "PixelCap.app")
        let info = NSDictionary(contentsOf: new.appending(path: "Contents/Info.plist"))
        guard info?["CFBundleIdentifier"] as? String == "com.pixelcap.app",
              (info?["CFBundleShortVersionString"] as? String).flatMap(AppVersion.init) == release.version,
              release.version > current
        else { throw Failure.badApp }
        try run("/usr/bin/codesign", "--verify", "--strict", new.path)

        try files.moveItem(at: app, to: old)
        do {
            try files.moveItem(at: new, to: app)
        } catch {
            try files.moveItem(at: old, to: app)
            throw error
        }
    }

    /// Opens `app` once this process has gone.
    static func reopenAfterQuit(_ app: URL) throws {
        let shell = Process()
        shell.executableURL = URL(filePath: "/bin/sh")
        shell.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; open \"$2\"", "sh", "\(getpid())", app.path]
        try shell.run()
    }

    private func fetch(_ url: URL, missingIsNil: Bool = false) async throws -> Data? {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForResource = 300
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(from: url)
        if let status = (response as? HTTPURLResponse)?.statusCode, status != 200 {
            if status == 404, missingIsNil { return nil }
            throw Failure.badReply
        }
        return data
    }

    private func run(_ tool: String, _ arguments: String...) throws {
        let process = Process()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw Failure.toolFailed(tool) }
    }
}
