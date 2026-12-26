import CBcrypt
import Crypto
import CryptoExtras
import Foundation

/// Archivo de clave privada OpenSSH (openssh/PROTOCOL.key), quizá protegido con contraseña.
///
/// La parte pública no está cifrada, así que el tipo y la huella se conocen sin la contraseña.
public struct SSHKeyFile: Sendable {
    /// Huella de la clave pública, como la muestra `ssh-keygen -l`.
    public let fingerprint: String
    public var isEncrypted: Bool { encryption != nil }

    private struct Encryption {
        let keySize: Int
        let isCBC: Bool
        let salt: [UInt8]
        let rounds: Int
    }
    private let encryption: Encryption?
    private let secret: Data

    public init(contentsOf data: Data) throws {
        guard let text = String(data: data, encoding: .utf8) else { throw SSHError.invalidPrivateKey }
        try self.init(openSSH: text)
    }

    public init(openSSH text: String) throws {
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        guard let begin = lines.firstIndex(of: "-----BEGIN OPENSSH PRIVATE KEY-----") else {
            if lines.contains(where: { $0.contains("BEGIN RSA PRIVATE KEY") }) {
                throw SSHError.unsupportedKeyType("RSA")
            }
            throw SSHError.invalidPrivateKey
        }
        guard let end = lines.firstIndex(of: "-----END OPENSSH PRIVATE KEY-----"), begin < end,
            let blob = Data(base64Encoded: lines[(begin + 1)..<end].joined())
        else { throw SSHError.invalidPrivateKey }

        var reader = Reader(blob)
        guard try reader.bytes(15) == Array("openssh-key-v1\0".utf8) else { throw SSHError.invalidPrivateKey }
        let cipher = try reader.text()
        let kdf = try reader.text()
        var options = Reader(Data(try reader.string()))
        guard try reader.uint32() == 1 else { throw SSHError.invalidPrivateKey }
        let publicKey = Data(try reader.string())
        secret = Data(try reader.string())

        var header = Reader(publicKey)
        let type = try header.text()
        guard type != "ssh-rsa" else { throw SSHError.unsupportedKeyType("RSA") }
        fingerprint = HostKey.fingerprint(of: publicKey)

        guard cipher != "none" else {
            encryption = nil
            return
        }
        let sizes = ["aes128-ctr": 16, "aes192-ctr": 24, "aes256-ctr": 32, "aes256-cbc": 32]
        guard let keySize = sizes[cipher] else { throw SSHError.unsupportedKeyCipher(cipher) }
        guard kdf == "bcrypt", secret.count.isMultiple(of: 16) else { throw SSHError.invalidPrivateKey }
        let salt = try options.string()
        let rounds = Int(try options.uint32())
        // El límite solo evita que un archivo dañado bloquee la app; ssh-keygen usa 16 o 24
        guard !salt.isEmpty, (1...10_000).contains(rounds) else { throw SSHError.invalidPrivateKey }
        encryption = Encryption(keySize: keySize, isCBC: cipher == "aes256-cbc", salt: salt, rounds: rounds)
    }

    /// Extrae la clave. Con contraseña tarda a propósito (décimas de segundo): no llamar desde el hilo principal.
    public func privateKey(passphrase: String? = nil) throws -> SSHPrivateKey {
        var plain = secret
        if let encryption {
            guard let passphrase else { throw SSHError.encryptedPrivateKey }
            guard !passphrase.isEmpty else { throw SSHError.wrongPassphrase }
            let size = encryption.keySize
            let material = bcryptPBKDF(
                passphrase: Data(passphrase.utf8), salt: encryption.salt, rounds: encryption.rounds, count: size + 16)
            let key = SymmetricKey(data: material.prefix(size)), iv = material.suffix(16)
            plain =
                encryption.isCBC
                ? try AES._CBC.decrypt(secret, using: key, iv: .init(ivBytes: iv), noPadding: true)
                : try AES._CTR.decrypt(secret, using: key, nonce: .init(nonceBytes: iv))
        }
        // Dos enteros iguales al principio indican que se ha descifrado bien
        var reader = Reader(plain)
        guard try reader.uint32() == reader.uint32() else {
            throw isEncrypted ? SSHError.wrongPassphrase : SSHError.invalidPrivateKey
        }
        return try SSHPrivateKey(secret: plain.dropFirst(8))
    }
}

/// `bcrypt_pbkdf` de OpenBSD: PBKDF2 con bcrypt y la salida entrelazada.
func bcryptPBKDF(passphrase: Data, salt: [UInt8], rounds: Int, count: Int) -> [UInt8] {
    let password = Array(SHA512.hash(data: passphrase))
    func hash(_ salt: [UInt8]) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: 32)
        cbcrypt_hash(password, Array(SHA512.hash(data: salt)), &out)
        return out
    }

    let stride = (count + 31) / 32
    var key = [UInt8](repeating: 0, count: count)
    for block in 0..<stride {
        var round = hash(salt + withUnsafeBytes(of: UInt32(block + 1).bigEndian, Array.init))
        var out = round
        for _ in 1..<rounds {
            round = hash(round)
            for i in out.indices { out[i] ^= round[i] }
        }
        for (i, byte) in out.enumerated() where i * stride + block < count {
            key[i * stride + block] = byte
        }
    }
    return key
}
