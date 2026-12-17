import CryptoKit
import Foundation

/// A version such as "1.2.3" or "v1.2.3".
public struct AppVersion: Comparable, Sendable, CustomStringConvertible {
    private let parts: [Int]

    public init?(_ text: String) {
        let fields = (text.hasPrefix("v") ? text.dropFirst() : text[...]).split(separator: ".", omittingEmptySubsequences: false)
        let parts = fields.compactMap { $0.allSatisfy(\.isNumber) ? Int($0) : nil }
        guard fields.count == 3, parts.count == 3 else { return nil }
        self.parts = parts
    }

    public var description: String { parts.map(String.init).joined(separator: ".") }

    public static func < (a: Self, b: Self) -> Bool { a.parts.lexicographicallyPrecedes(b.parts) }
}

/// A published version with everything needed to install it.
public struct Release: Equatable, Sendable {
    public var version: AppVersion
    public var archive: URL
    public var signature: URL

    public init(version: AppVersion, archive: URL, signature: URL) {
        self.version = version
        self.archive = archive
        self.signature = signature
    }

    /// Extracts `(owner, repo)` from a GitHub latest-release feed URL.
    public static func repository(from feed: URL) -> (owner: String, repo: String)? {
        let parts = feed.pathComponents
        guard parts.count == 6,
              parts[0] == "/", parts[1] == "repos", parts[4] == "releases", parts[5] == "latest",
              !parts[2].isEmpty, !parts[3].isEmpty,
              parts[2] != ".", parts[2] != "..",
              parts[3] != ".", parts[3] != ".."
        else { return nil }
        return (parts[2], parts[3])
    }

    /// Whether an updater redirect target is on GitHub over HTTPS.
    public static func isAllowedRedirect(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              url.user == nil, url.password == nil,
              url.port == nil || url.port == 443,
              let host = url.host()?.lowercased()
        else { return false }
        if host == "github.com" || host == "api.github.com" { return true }
        let suffix = ".githubusercontent.com"
        guard host.hasSuffix(suffix) else { return false }
        let prefix = host.dropLast(suffix.count)
        return !prefix.isEmpty && !prefix.hasPrefix(".") && !prefix.hasSuffix(".")
    }

    /// Reads GitHub's "latest release" reply. Nil if it isn't one we can install.
    public init?(github data: Data, feed: URL) {
        struct Reply: Decodable {
            struct Asset: Decodable { var name: String; var browser_download_url: URL }
            var tag_name: String
            var assets: [Asset]
        }
        guard let (owner, repo) = Self.repository(from: feed),
              let reply = try? JSONDecoder().decode(Reply.self, from: data),
              let version = AppVersion(reply.tag_name)
        else { return nil }
        func link(_ name: String) -> URL? {
            reply.assets.first { asset in
                let url = asset.browser_download_url
                let parts = url.pathComponents
                return asset.name == name
                    && url.scheme?.lowercased() == "https"
                    && url.host()?.lowercased() == "github.com"
                    && url.port == nil && url.user == nil && url.password == nil
                    && parts.count > 5
                    && !parts.contains(".") && !parts.contains("..")
                    && parts[0] == "/"
                    && parts[1].lowercased() == owner.lowercased()
                    && parts[2].lowercased() == repo.lowercased()
                    && parts[3] == "releases" && parts[4] == "download"
            }?.browser_download_url
        }
        guard let archive = link("PixelCap-\(version).zip"), let signature = link("PixelCap-\(version).zip.sig") else { return nil }
        self.init(version: version, archive: archive, signature: signature)
    }
}

public enum UpdateSignature {
    /// Whether the owner of `publicKey` signed exactly this archive.
    public static func isValid(_ signature: Data, for archive: Data, publicKey: String) -> Bool {
        guard let keyData = Data(base64Encoded: publicKey),
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: keyData),
              let raw = Data(base64Encoded: signature, options: .ignoreUnknownCharacters)
        else { return false }
        return key.isValidSignature(raw, for: archive)
    }
}
