// Signs an update so installed copies will accept it, writing <zip>.sig.
// Usage: PIXELCAP_UPDATE_KEY=<private key> swift sign-update.swift <zip> <Info.plist>
// With no arguments, prints the public key to put in Info.plist.
import CryptoKit
import Foundation

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

guard let text = ProcessInfo.processInfo.environment["PIXELCAP_UPDATE_KEY"], let raw = Data(base64Encoded: text.trimmingCharacters(in: .whitespacesAndNewlines)),
      let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw)
else { fail("PIXELCAP_UPDATE_KEY is missing or not a valid key.") }
let publicKey = key.publicKey.rawRepresentation.base64EncodedString()

let arguments = CommandLine.arguments
guard arguments.count == 3 else {
    print(publicKey)
    exit(0)
}
// A release signed with the wrong key would look fine but never install.
guard NSDictionary(contentsOfFile: arguments[2])?["PixelCapUpdateKey"] as? String == publicKey else {
    fail("This key doesn't match PixelCapUpdateKey in \(arguments[2]).")
}
let signature = try key.signature(for: Data(contentsOf: URL(filePath: arguments[1])))
try Data(signature.base64EncodedString().utf8).write(to: URL(filePath: arguments[1] + ".sig"))
print("Signed \(arguments[1])")
