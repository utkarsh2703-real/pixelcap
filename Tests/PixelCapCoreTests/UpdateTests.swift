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

private func reply(tag: String = "v1.1.0", assets: [String] = ["PixelCap-1.1.0.dmg", "PixelCap-1.1.0.zip", "PixelCap-1.1.0.zip.sig"], scheme: String = "https", host: String = "github.com") -> Data {
    let list = assets.map { #"{"name":"\#($0)","browser_download_url":"\#(scheme)://\#(host)/\#($0)","size":1}"# }
    return Data(#"{"tag_name":"\#(tag)","draft":false,"assets":[\#(list.joined(separator: ","))]}"#.utf8)
}

@Test func readsAGitHubRelease() throws {
    let release = try #require(Release(github: reply()))
    #expect(release.version == AppVersion("1.1.0"))
    #expect(release.archive.absoluteString == "https://github.com/PixelCap-1.1.0.zip")
    #expect(release.signature.absoluteString == "https://github.com/PixelCap-1.1.0.zip.sig")
}

@Test func ignoresReleasesItCannotInstall() {
    #expect(Release(github: Data("nonsense".utf8)) == nil)
    #expect(Release(github: reply(tag: "nightly")) == nil)
    #expect(Release(github: reply(assets: ["PixelCap-1.1.0.zip"])) == nil)
    #expect(Release(github: reply(assets: ["PixelCap-1.0.0.zip", "PixelCap-1.0.0.zip.sig"])) == nil)
    #expect(Release(github: reply(scheme: "http")) == nil)
    for host in ["example.com", "github.com.example.com", "notgithub.com", "github.com@example.com"] { #expect(Release(github: reply(host: host)) == nil) }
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
