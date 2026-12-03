import Foundation
import CryptoKit
import Darwin

// Sparkle 2's key-file format is a base64-encoded 32-byte Ed25519 seed.
// Only the public key goes to stdout. Never overwrite an existing private key.
guard CommandLine.arguments.count == 2 else { fatalError("Usage: GenerateUpdateKey.swift PRIVATE_KEY_FILE") }
let url = URL(fileURLWithPath: CommandLine.arguments[1]).standardizedFileURL
umask(0o077)
try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
let key: Curve25519.Signing.PrivateKey
if FileManager.default.fileExists(atPath: url.path) {
    let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
    guard attrs[.type] as? FileAttributeType == .typeRegular,
          (attrs[.size] as? NSNumber)?.intValue ?? 4097 < 4096,
          let seed = Data(base64Encoded: try String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)), seed.count == 32 else { fatalError("Invalid private key file") }
    key = try Curve25519.Signing.PrivateKey(rawRepresentation: seed)
} else {
    key = Curve25519.Signing.PrivateKey()
    try Data(key.rawRepresentation.base64EncodedString().utf8).write(to: url, options: .withoutOverwriting)
}
try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
print(key.publicKey.rawRepresentation.base64EncodedString())
