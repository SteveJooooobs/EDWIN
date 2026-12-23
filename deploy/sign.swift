import Foundation
import CryptoKit

let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/edwin-release")
let file = folder.appendingPathComponent("signing.key")
if CommandLine.arguments[1] == "--init" {
    try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
    let key = Curve25519.Signing.PrivateKey()
    try key.rawRepresentation.write(to:file,options:.withoutOverwriting)
    try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:file.path)
    print(key.publicKey.rawRepresentation.base64EncodedString())
} else {
    let key = try Curve25519.Signing.PrivateKey(rawRepresentation:Data(contentsOf:file))
    let url = URL(fileURLWithPath:CommandLine.arguments[1])
    let digest = SHA256.hash(data:try Data(contentsOf:url,options:.mappedIfSafe))
    let message = Data(url.lastPathComponent.utf8) + Data(digest)
    let signature = try key.signature(for:message)
    guard key.publicKey.rawRepresentation.base64EncodedString() == CommandLine.arguments[2] else {
        FileHandle.standardError.write(Data("发布密钥与应用公钥不匹配。\n".utf8))
        exit(1)
    }
    print(signature.base64EncodedString())
}
