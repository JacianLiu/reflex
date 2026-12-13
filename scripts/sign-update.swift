// Maintainer tool. Keep the raw private key outside the repository.
import CryptoKit
import Darwin
import Foundation

struct Manifest: Encodable {
    let schema = 1
    let version: String
    let expires: Date
    let asset: URL
    let bytes: Int
    let sha256: String
}

struct Envelope: Encodable {
    let payload: Data
    let signature: Data
}

func fail(_ message: String) -> Never {
    fputs(message + "\n", stderr)
    exit(2)
}

func generate(_ path: String) throws {
    let key = Curve25519.Signing.PrivateKey()
    let fd = Darwin.open(path, O_WRONLY | O_CREAT | O_EXCL, S_IRUSR | S_IWUSR)
    guard fd >= 0 else { fail("Could not create a new private key at that path.") }
    let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    try file.write(contentsOf: key.rawRepresentation)
    try file.close()
    print(key.publicKey.rawRepresentation.base64EncodedString())
}

let args = Array(CommandLine.arguments.dropFirst())
if args.count == 2 && args[0] == "--generate" {
    try generate(args[1])
    exit(0)
}
if args.count == 2 && args[0] == "--public-key" {
    let key = try Curve25519.Signing.PrivateKey(rawRepresentation: Data(contentsOf: URL(fileURLWithPath: args[1])))
    print(key.publicKey.rawRepresentation.base64EncodedString())
    exit(0)
}
guard args.count == 6, args[0] == "--sign" else {
    fail("""
    Usage:
      swift scripts/sign-update.swift --generate /private/path/reflex-update.key
      swift scripts/sign-update.swift --public-key /private/path/reflex-update.key
      swift scripts/sign-update.swift --sign /private/path/reflex-update.key dist/Reflex.dmg 1.0.1 https://host/Reflex.dmg dist/update.json
    """)
}
let version = args[3]
guard version.range(of: #"^[0-9]{1,6}\.[0-9]{1,6}\.[0-9]{1,6}$"#, options: .regularExpression) != nil,
      let url = URL(string: args[4]), url.scheme == "https", url.host?.isEmpty == false,
      url.user == nil, url.password == nil, url.pathExtension.lowercased() == "dmg" else {
    fail("Use a three-part release version and a direct HTTPS disk image URL.")
}
let key = try Curve25519.Signing.PrivateKey(rawRepresentation: Data(contentsOf: URL(fileURLWithPath: args[1])))
let image = try FileHandle(forReadingFrom: URL(fileURLWithPath: args[2]))
defer { try? image.close() }
var hash = SHA256()
var count = 0
while let part = try image.read(upToCount: 256 * 1024), !part.isEmpty {
    count += part.count
    guard count <= 128 * 1024 * 1024 else { fail("Disk image exceeds the app's download limit.") }
    hash.update(data: part)
}
guard count > 0 else { fail("Disk image is empty.") }
let manifest = Manifest(version: version, expires: Date() + 30 * 86400, asset: url, bytes: count,
                        sha256: hash.finalize().map { String(format: "%02x", $0) }.joined())
let encoder = JSONEncoder()
encoder.dateEncodingStrategy = .iso8601
encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
let payload = try encoder.encode(manifest)
let envelope = Envelope(payload: payload, signature: try key.signature(for: payload))
try encoder.encode(envelope).write(to: URL(fileURLWithPath: args[5]), options: .atomic)
