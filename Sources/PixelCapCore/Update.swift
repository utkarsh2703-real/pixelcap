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

    /// Reads GitHub's "latest release" reply. Nil if it isn't one we can install.
    public init?(github data: Data) {
        struct Reply: Decodable {
            struct Asset: Decodable { var name: String; var browser_download_url: URL }
            var tag_name: String
            var assets: [Asset]
        }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data), let version = AppVersion(reply.tag_name) else { return nil }
        func link(_ name: String) -> URL? {
            reply.assets.first { $0.name == name && $0.browser_download_url.scheme == "https" && $0.browser_download_url.host() == "github.com" }?.browser_download_url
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
