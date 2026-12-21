import AppKit
import PixelCapBridge

enum HelperStatus: Equatable, Sendable {
    case ready
    case missing
    case wrongVersion(Int)
    case failed(String)
}

enum HelperInstallResult: Equatable, Sendable {
    case installed
    case cancelled
    case failed(String)
}

struct HelperClient: Sendable {
    static let expectedVersion = Int(PIXELCAP_HELPER_VERSION)
    static let defaultTimeoutMs: UInt64 = 3_000
    static let removeTimeoutMs: UInt64 = 5_000
    static let manualRemovalCommand =
        "sudo launchctl bootout system/com.pixelcap.helper; sudo rm -f \(PIXELCAP_HELPER_PLIST_PATH) \(PIXELCAP_HELPER_PATH)"

    var isSupported: @Sendable () -> Bool
    var status: @Sendable () -> HelperStatus
    var setLimit: @Sendable (Int) throws -> Void
    var remove: @Sendable () throws -> Void
    /// `stillWanted` is asked just before the password window.
    var install: @Sendable (_ stillWanted: @escaping @MainActor @Sendable () -> Bool) -> HelperInstallResult
    var isInstalledOnDisk: @Sendable () -> Bool

    static let live = HelperClient(
        isSupported: { PowerUILimiter.lowLimitsSupported },
        status: {
            var version: Int64 = 0
            var message = [CChar](repeating: 0, count: 256)
            let code = message.withUnsafeMutableBufferPointer {
                pixelcap_helper_version(&version, defaultTimeoutMs, $0.baseAddress, $0.count)
            }
            switch code {
            case PIXELCAP_HELPER_OK:
                return Int(version) == expectedVersion ? .ready : .wrongVersion(Int(version))
            case PIXELCAP_HELPER_UNAVAILABLE:
                return .missing
            default:
                return .failed(String(cString: message))
            }
        },
        setLimit: { limit in
            var message = [CChar](repeating: 0, count: 256)
            let code = message.withUnsafeMutableBufferPointer {
                pixelcap_helper_set_limit(Int32(limit), defaultTimeoutMs, $0.baseAddress, $0.count)
            }
            guard code == PIXELCAP_HELPER_OK else {
                throw PowerUILimiter.Failure(errorDescription: String(cString: message))
            }
        },
        remove: {
            var message = [CChar](repeating: 0, count: 256)
            let code = message.withUnsafeMutableBufferPointer {
                pixelcap_helper_remove(removeTimeoutMs, $0.baseAddress, $0.count)
            }
            guard code == PIXELCAP_HELPER_OK else {
                throw PowerUILimiter.Failure(errorDescription: String(cString: message))
            }
        },
        install: { HelperInstaller.install(stillWanted: $0) },
        isInstalledOnDisk: { isInstalledOnDisk() }
    )

    static func isInstalledOnDisk(
        helperPath: String = PIXELCAP_HELPER_PATH,
        plistPath: String = PIXELCAP_HELPER_PLIST_PATH
    ) -> Bool {
        func exists(_ path: String) -> Bool {
            var st = stat()
            return lstat(path, &st) == 0
        }
        return exists(helperPath) || exists(plistPath)
    }
}

enum HelperInstaller {
    static let appleScript = """
    on run argv
        do shell script "/bin/sh -c " & quoted form of (item 1 of argv) & " pixelcap-install " & quoted form of (item 2 of argv) & " " & quoted form of (item 3 of argv) with prompt "PixelCap wants to add its helper for charge limits below 80%." with administrator privileges
    end run
    """

    static let installScript = #"""
    set -eu
    PATH=/usr/bin:/bin:/usr/sbin:/sbin
    export PATH
    umask 077

    [ "$#" -eq 2 ] || { echo "usage error" >&2; exit 1; }
    SRC="$1"
    EXPECTED="$2"

    case "$EXPECTED" in
        *[!0-9a-f]*) echo "invalid hash" >&2; exit 1 ;;
    esac
    [ "${#EXPECTED}" -eq 64 ] || { echo "invalid hash length" >&2; exit 1; }

    [ -f "$SRC" ] && [ ! -L "$SRC" ] || { echo "invalid helper source" >&2; exit 1; }

    HELPER_DIR="/Library/PrivilegedHelperTools"
    PLIST_DIR="/Library/LaunchDaemons"
    HELPER_DST="$HELPER_DIR/com.pixelcap.helper"
    PLIST_DST="$PLIST_DIR/com.pixelcap.helper.plist"

    if [ -L "$HELPER_DIR" ] || [ -L "$PLIST_DIR" ]; then
        echo "destination directory is a symlink" >&2
        exit 1
    fi
    if [ ! -d "$HELPER_DIR" ]; then
        /bin/mkdir -p -m 1755 "$HELPER_DIR"
        /usr/sbin/chown root:wheel "$HELPER_DIR"
    fi
    if [ ! -d "$PLIST_DIR" ]; then
        /bin/mkdir -p -m 755 "$PLIST_DIR"
        /usr/sbin/chown root:wheel "$PLIST_DIR"
    fi

    TMPDIR_STAGE="$(/usr/bin/mktemp -d "$HELPER_DIR/.pixelcap-install.XXXXXXXX")"
    /usr/sbin/chown root:wheel "$TMPDIR_STAGE"
    /bin/chmod 700 "$TMPDIR_STAGE"

    INSTALLED_HELPER=0
    INSTALLED_PLIST=0
    cleanup() {
        /bin/rm -rf "$TMPDIR_STAGE"
    }
    rollback() {
        if [ "$INSTALLED_PLIST" -eq 1 ]; then
            /bin/rm -f "$PLIST_DST"
        fi
        if [ "$INSTALLED_HELPER" -eq 1 ]; then
            /bin/rm -f "$HELPER_DST"
        fi
        cleanup
    }
    trap rollback EXIT

    /bin/cp -P "$SRC" "$TMPDIR_STAGE/helper"
    [ -f "$TMPDIR_STAGE/helper" ] && [ ! -L "$TMPDIR_STAGE/helper" ] || { echo "copied file is not regular" >&2; exit 1; }

    ACTUAL="$(/usr/bin/shasum -a 256 < "$TMPDIR_STAGE/helper" | /usr/bin/awk '{print $1}')"
    [ "$ACTUAL" = "$EXPECTED" ] || { echo "helper hash mismatch" >&2; exit 1; }

    /usr/sbin/chown root:wheel "$TMPDIR_STAGE/helper"
    /bin/chmod 755 "$TMPDIR_STAGE/helper"

    /bin/cat <<'PLIST' > "$TMPDIR_STAGE/plist"
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0">
    <dict>
        <key>Label</key>
        <string>com.pixelcap.helper</string>
        <key>ProgramArguments</key>
        <array>
            <string>/Library/PrivilegedHelperTools/com.pixelcap.helper</string>
        </array>
        <key>MachServices</key>
        <dict>
            <key>com.pixelcap.helper</key>
            <true/>
        </dict>
    </dict>
    </plist>
    PLIST
    /usr/sbin/chown root:wheel "$TMPDIR_STAGE/plist"
    /bin/chmod 644 "$TMPDIR_STAGE/plist"

    if [ -L "$HELPER_DST" ] || [ -L "$PLIST_DST" ]; then
        echo "destination file is a symlink" >&2
        exit 1
    fi

    /bin/mv -f "$TMPDIR_STAGE/helper" "$HELPER_DST"
    INSTALLED_HELPER=1
    /bin/mv -f "$TMPDIR_STAGE/plist" "$PLIST_DST"
    INSTALLED_PLIST=1

    /bin/launchctl bootout system/com.pixelcap.helper >/dev/null 2>&1 || true
    # A copy that was still running can take a moment to go.
    tries=0
    until /bin/launchctl bootstrap system "$PLIST_DST"; do
        tries=$((tries + 1))
        [ "$tries" -lt 5 ] || exit 1
        /bin/sleep 0.5
    done

    trap - EXIT
    cleanup
    """#

    static func helperBinaryURL(bundle: Bundle = .main) -> URL {
        bundle.bundleURL.appending(path: "Contents/Helpers/PixelCapHelper")
    }

    static func runInstaller(_ arguments: [String], source: String = appleScript) -> HelperInstallResult {
        let list = NSAppleEventDescriptor.list()
        for (index, argument) in arguments.enumerated() { list.insert(NSAppleEventDescriptor(string: argument), at: index + 1) }
        let event = NSAppleEventDescriptor(eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEOpenApplication),
                                           targetDescriptor: nil, returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        event.setParam(list, forKeyword: keyDirectObject)
        var error: NSDictionary?
        guard let script = NSAppleScript(source: source) else { return .failed("installer script is broken") }
        script.executeAppleEvent(event, error: &error)
        guard let error else { return .installed }
        if error[NSAppleScript.errorNumber] as? Int == userCanceledErr { return .cancelled }
        return .failed(error[NSAppleScript.errorMessage] as? String ?? "installer failed")
    }

    static func install(
        bundle: Bundle = .main,
        stillWanted: @MainActor () -> Bool,
        runScript: ([String]) -> HelperInstallResult = { runInstaller($0) },
        verifyStatus: () -> HelperStatus = { HelperClient.live.status() }
    ) -> HelperInstallResult {
        let sourceURL = helperBinaryURL(bundle: bundle)
        // Written when the app was built and read when it launched, so a helper swapped in since then is refused.
        guard let hashHex = bundle.object(forInfoDictionaryKey: "PixelCapHelperSHA256") as? String else {
            return .failed("no helper hash in this build")
        }

        // Run by PixelCap itself, so the password window names PixelCap and not "osascript".
        // NSAppleScript is main-thread only. Asking there too means a change of mind can't slip in before the window.
        func run() -> HelperInstallResult {
            MainActor.assumeIsolated { stillWanted() } ? runScript([installScript, sourceURL.path, hashHex]) : .cancelled
        }
        let result = Thread.isMainThread ? run() : DispatchQueue.main.sync(execute: run)
        guard result == .installed else { return result }

        for attempt in 0..<3 {
            if verifyStatus() == .ready { return .installed }
            if attempt < 2 { Thread.sleep(forTimeInterval: 0.1) }
        }
        return .failed("helper did not respond after install")
    }
}
