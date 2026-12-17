import CryptoKit
import Foundation
import Testing
@testable import PixelCapCore

@Test func versionsCompareByNumber() throws {
    func v(_ text: String) throws -> AppVersion { try #require(AppVersion(text)) }
    #expect(try v("1.2.3") == v("v1.2.3") && v("v1.2.3").description == "1.2.3")
    #expect(try v("1.9.0") < v("1.10.0") && v("0.9.9") < v("1.0.0") && v("1.0.0") < v("1.0.1"))
    #expect(try !(v("1.0.0") < v("1.0.0")))
    for text in ["", "1", "1.2", "1.2.3.4", "1.2.x", "1..3", "1.2.-3", "1.2.3-beta", "99999999999999999999.0.0"] { #expect(AppVersion(text) == nil) }
}

private let testFeed = URL(string: "https://api.github.com/repos/owner/pixelcap/releases/latest")!

private func reply(
    tag: String = "v1.1.0",
    assets: [String] = ["PixelCap-1.1.0.dmg", "PixelCap-1.1.0.zip", "PixelCap-1.1.0.zip.sig"],
    scheme: String = "https",
    host: String = "github.com",
    pathPrefix: String = "/owner/pixelcap/releases/download/v1.1.0"
) -> Data {
    let list = assets.map { #"{"name":"\#($0)","browser_download_url":"\#(scheme)://\#(host)\#(pathPrefix)/\#($0)","size":1}"# }
    return Data(#"{"tag_name":"\#(tag)","draft":false,"assets":[\#(list.joined(separator: ","))]}"#.utf8)
}

@Test func readsAGitHubRelease() throws {
    let release = try #require(Release(github: reply(), feed: testFeed))
    #expect(release.version == AppVersion("1.1.0"))
    #expect(release.archive.absoluteString == "https://github.com/owner/pixelcap/releases/download/v1.1.0/PixelCap-1.1.0.zip")
    #expect(release.signature.absoluteString == "https://github.com/owner/pixelcap/releases/download/v1.1.0/PixelCap-1.1.0.zip.sig")
}

@Test func ignoresReleasesItCannotInstall() {
    #expect(Release(github: Data("nonsense".utf8), feed: testFeed) == nil)
    #expect(Release(github: reply(tag: "nightly"), feed: testFeed) == nil)
    #expect(Release(github: reply(assets: ["PixelCap-1.1.0.zip"]), feed: testFeed) == nil)
    #expect(Release(github: reply(assets: ["PixelCap-1.0.0.zip", "PixelCap-1.0.0.zip.sig"]), feed: testFeed) == nil)
    #expect(Release(github: reply(scheme: "http"), feed: testFeed) == nil)
    for host in ["example.com", "github.com.example.com", "notgithub.com", "github.com@example.com", "github.com:8443"] {
        #expect(Release(github: reply(host: host), feed: testFeed) == nil)
    }
    // Wrong repo, wrong owner, wrong path, or traversal are rejected.
    for pathPrefix in [
        "/other/pixelcap/releases/download/v1.1.0",
        "/owner/other/releases/download/v1.1.0",
        "/owner/pixelcap/raw/main",
        "/owner/pixelcap/releases/download/../../other/pixelcap/releases/download/v1.1.0",
        "/owner/pixelcap/releases/download/%2e%2e/v1.1.0",
    ] {
        #expect(Release(github: reply(pathPrefix: pathPrefix), feed: testFeed) == nil)
    }
    // Malformed feed paths are rejected.
    #expect(Release(github: reply(), feed: URL(string: "https://api.github.com/latest")!) == nil)
    #expect(Release(github: reply(), feed: URL(string: "https://api.github.com/repos/../pixelcap/releases/latest")!) == nil)
}

@Test func redirectHostAllowlist() {
    for allowed in [
        "https://github.com/owner/pixelcap/releases/download/v1.1.0/PixelCap-1.1.0.zip",
        "https://api.github.com/repos/owner/pixelcap/releases/latest",
        "https://objects.githubusercontent.com/github-production-release-asset-1/asset",
        "https://release-assets.githubusercontent.com/github-production-release-asset-1/asset",
        "https://cdn.githubusercontent.com/asset",
        "https://GITHUB.COM:443/owner/pixelcap/releases/download/v1.1.0/asset",
    ] {
        #expect(Release.isAllowedRedirect(URL(string: allowed)!))
    }
    for blocked in [
        "http://github.com/owner/pixelcap/releases/download/v1.1.0/asset",
        "http://objects.githubusercontent.com/asset",
        "file:///tmp/asset",
        "https://example.com/asset",
        "https://github.com.evil.com/asset",
        "https://notgithub.com/asset",
        "https://githubusercontent.com/asset",
        "https://.githubusercontent.com/asset",
        "https://foo..githubusercontent.com/asset",
        "https://notgithubusercontent.com/asset",
        "https://github.com:8443/asset",
        "https://user@github.com/asset",
    ] {
        #expect(!Release.isAllowedRedirect(URL(string: blocked)!))
    }
}

@Test func acceptsOnlyTheOwnersSignature() throws {
    let key = Curve25519.Signing.PrivateKey(), archive = Data("app".utf8)
    let owner = key.publicKey.rawRepresentation.base64EncodedString()
    let signature = Data(try key.signature(for: archive).base64EncodedString().utf8)
    #expect(UpdateSignature.isValid(signature, for: archive, publicKey: owner))
    #expect(UpdateSignature.isValid(signature + Data("\n".utf8), for: archive, publicKey: owner))
    #expect(!UpdateSignature.isValid(signature, for: Data("apq".utf8), publicKey: owner))
    let other = Curve25519.Signing.PrivateKey().publicKey.rawRepresentation.base64EncodedString()
    #expect(!UpdateSignature.isValid(signature, for: archive, publicKey: other))
    #expect(!UpdateSignature.isValid(Data(), for: archive, publicKey: owner))
    #expect(!UpdateSignature.isValid(signature, for: archive, publicKey: ""))
}
