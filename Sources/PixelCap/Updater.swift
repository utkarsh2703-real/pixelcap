import Foundation
import PixelCapCore

/// Finds new versions on GitHub and swaps them in. The only code that uses the
/// network; it sends nothing about the owner or the battery.
struct Updater: Sendable {
    enum Failure: Error, Equatable { case badReply, tooBig, badSignature, badApp, toolFailed(String) }

    /// The most bytes each download may have. v0.10.0's archive is 3.4 MB.
    enum Limit { static let feed = 1_000_000, signature = 4_000, archive = 50_000_000 }

    let feed: URL
    let publicKey: String
    let current: AppVersion

    /// Nil when the app wasn't packaged with update details, as in tests.
    static func standard(_ bundle: Bundle = .main) -> Updater? {
        guard let feed = (bundle.object(forInfoDictionaryKey: "PixelCapUpdateFeed") as? String).flatMap(URL.init(string:)),
              feed.scheme?.lowercased() == "https",
              feed.host()?.lowercased() == "api.github.com",
              feed.port == nil, feed.user == nil, feed.password == nil,
              Release.repository(from: feed) != nil,
              let key = bundle.object(forInfoDictionaryKey: "PixelCapUpdateKey") as? String,
              let current = (bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String).flatMap(AppVersion.init)
        else { return nil }
        return Updater(feed: feed, publicKey: key, current: current)
    }

    /// The newest release, if it's newer than this one.
    func check() async throws -> Release? {
        // 404 means nothing has been released yet.
        guard let data = try await fetch(feed, limit: Limit.feed, missingIsNil: true) else { return nil }
        guard let release = Release(github: data, feed: feed) else { throw Failure.badReply }
        return release.version > current ? release : nil
    }

    /// Replaces `app` with `release`. Until everything has been checked, and if
    /// anything fails, `app` is left as it was.
    func install(_ release: Release, over app: URL) async throws {
        guard let signature = try await fetch(release.signature, limit: Limit.signature),
              let archive = try await fetch(release.archive, limit: Limit.archive) else { throw Failure.badReply }
        guard UpdateSignature.isValid(signature, for: archive, publicKey: publicKey) else { throw Failure.badSignature }

        // On the same disk as the app, so the swap is a quick rename.
        let files = FileManager.default
        let work = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        defer { try? files.removeItem(at: work) }
        let zip = work.appending(path: "update.zip"), unpacked = work.appending(path: "new"), old = work.appending(path: "old.app")
        try archive.write(to: zip)
        try run("/usr/bin/ditto", "-x", "-k", zip.path, unpacked.path)

        // The signed app must say it's the promised version, so an old release
        // can't be passed off as a new one.
        let new = unpacked.appending(path: "PixelCap.app")
        var st = stat()
        guard lstat(new.path, &st) == 0, (st.st_mode & S_IFMT) == S_IFDIR else { throw Failure.badApp }
        let info = NSDictionary(contentsOf: new.appending(path: "Contents/Info.plist"))
        guard info?["CFBundleIdentifier"] as? String == "com.pixelcap.app",
              (info?["CFBundleShortVersionString"] as? String).flatMap(AppVersion.init) == release.version,
              release.version > current
        else { throw Failure.badApp }
        try run("/usr/bin/codesign", "--verify", "--strict", "--deep", new.path)

        try Self.swap(app, with: new, parking: old)
    }

    /// Puts `new` in `app`'s place in one step, so there's always an app there.
    /// Disks that can't do that get two renames, undone if the second fails.
    static func swap(_ app: URL, with new: URL, parking old: URL, inOneStep exchange: (URL, URL) -> Bool = { renamex_np($0.path, $1.path, UInt32(RENAME_SWAP)) == 0 }) throws {
        if exchange(new, app) { return }
        let files = FileManager.default
        try files.moveItem(at: app, to: old)
        do {
            try files.moveItem(at: new, to: app)
        } catch {
            try files.moveItem(at: old, to: app)
            throw error
        }
    }

    /// Opens `app` once this process has gone, or after 30 seconds.
    /// For a moment after quitting, macOS still thinks the app is running and ignores the request,
    /// so this checks that it opened, and tries again if not. It looks often, so that quitting
    /// the new copy straight away isn't mistaken for a failed launch.
    /// Apps run without a language set, and then ps garbles accented paths; hence LC_ALL.
    @discardableResult
    static func reopenAfterQuit(_ app: URL, waitingFor pid: pid_t = getpid()) throws -> Process {
        let script = """
            for wait in $(/usr/bin/seq 150); do
              kill -0 "$1" 2>/dev/null || break
              /bin/sleep 0.2
            done
            program="$(/bin/realpath -- "$2/Contents/MacOS/PixelCap")" || exit 1
            for attempt in 1 2 3 4 5; do
              /bin/sleep 1
              /usr/bin/open -- "$2"
              for look in $(/usr/bin/seq 20); do
                LC_ALL=en_US.UTF-8 /bin/ps -xww -o comm= | /usr/bin/grep -Fxq -- "$program" && exit
                /bin/sleep 0.1
              done
            done
            exit 1
            """
        let shell = Process()
        shell.executableURL = URL(filePath: "/bin/sh")
        shell.arguments = ["-c", script, "sh", "\(pid)", app.path]
        try shell.run()
        return shell
    }

    private final class RedirectGuard: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping (URLRequest?) -> Void
        ) {
            guard let url = request.url, Release.isAllowedRedirect(url) else {
                task.cancel()
                completionHandler(nil)
                return
            }
            completionHandler(request)
        }
    }

    func fetch(_ url: URL, limit: Int, missingIsNil: Bool = false) async throws -> Data? {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForResource = 300
        let session = URLSession(configuration: configuration, delegate: RedirectGuard(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (bytes, response) = try await session.bytes(from: url)
        if let status = (response as? HTTPURLResponse)?.statusCode, status != 200 {
            if status == 404, missingIsNil { return nil }
            throw Failure.badReply
        }
        // The announced size can be missing or wrong, so count as well.
        guard response.expectedContentLength <= Int64(limit) else { throw Failure.tooBig }
        var data = Data()
        for try await byte in bytes {
            guard data.count < limit else { throw Failure.tooBig }
            data.append(byte)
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
