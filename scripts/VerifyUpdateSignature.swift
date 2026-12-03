import Foundation
import CryptoKit
// Public-key-only verification; safe to use without a private signing seed.
guard CommandLine.arguments.count == 4,
      let publicBytes = Data(base64Encoded: CommandLine.arguments[1]),
      let signature = Data(base64Encoded: CommandLine.arguments[3]) else { exit(2) }
let key = try Curve25519.Signing.PublicKey(rawRepresentation: publicBytes)
let data = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2]))
if key.isValidSignature(signature, for: data) { print("Valid Ed25519 archive signature") } else { fputs("Invalid Ed25519 archive signature\n", stderr); exit(1) }
