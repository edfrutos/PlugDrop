import Crypto
import Foundation
import NIOSSH

/// Clave privada en formato OpenSSH (`-----BEGIN OPENSSH PRIVATE KEY-----`).
///
/// Admite Ed25519 y ECDSA (P-256, P-384 y P-521). RSA no: swift-nio-ssh no la implementa.
public struct SSHPrivateKey: Sendable {
    let nioKey: NIOSSHPrivateKey

    /// Clave pública en una línea, como en `authorized_keys`.
    public var publicKey: String { String(openSSHPublicKey: nioKey.publicKey) }

    public init(contentsOf data: Data, passphrase: String? = nil) throws {
        self = try SSHKeyFile(contentsOf: data).privateKey(passphrase: passphrase)
    }

    public init(openSSH text: String, passphrase: String? = nil) throws {
        self = try SSHKeyFile(openSSH: text).privateKey(passphrase: passphrase)
    }

    /// Lee la parte privada, ya descifrada.
    init(secret data: Data) throws {
        var secret = Reader(data)
        let type = try secret.text()
        do {
            switch type {
            case "ssh-ed25519":
                _ = try secret.string()  // pública
                let pair = try secret.string()  // semilla (32) + pública (32)
                guard pair.count == 64 else { throw SSHError.invalidPrivateKey }
                nioKey = .init(ed25519Key: try .init(rawRepresentation: pair.prefix(32)))
            case "ecdsa-sha2-nistp256":
                nioKey = .init(p256Key: try .init(rawRepresentation: secret.scalar(32)))
            case "ecdsa-sha2-nistp384":
                nioKey = .init(p384Key: try .init(rawRepresentation: secret.scalar(48)))
            case "ecdsa-sha2-nistp521":
                nioKey = .init(p521Key: try .init(rawRepresentation: secret.scalar(66)))
            default:
                throw SSHError.unsupportedKeyType(type)
            }
        } catch let error as SSHError {
            throw error
        } catch {
            throw SSHError.invalidPrivateKey
        }
    }
}

/// Lector de los tipos binarios de SSH (RFC 4251 §5), con comprobación de límites.
struct Reader {
    private var rest: ArraySlice<UInt8>

    init(_ data: Data) { rest = Array(data)[...] }

    mutating func bytes(_ count: Int) throws -> [UInt8] {
        guard count >= 0, rest.count >= count else { throw SSHError.invalidPrivateKey }
        defer { rest = rest.dropFirst(count) }
        return Array(rest.prefix(count))
    }

    mutating func uint32() throws -> UInt32 {
        try bytes(4).reduce(0) { $0 << 8 | UInt32($1) }
    }

    mutating func string() throws -> [UInt8] {
        try bytes(Int(uint32()))
    }

    mutating func text() throws -> String {
        String(decoding: try string(), as: UTF8.self)
    }

    /// Escalar privado ECDSA: salta curva y punto público y ajusta el `mpint` al tamaño de la curva.
    mutating func scalar(_ size: Int) throws -> [UInt8] {
        _ = try string()
        _ = try string()
        let value = try string().drop { $0 == 0 }
        guard value.count <= size else { throw SSHError.invalidPrivateKey }
        return Array(repeating: 0, count: size - value.count) + value
    }
}
