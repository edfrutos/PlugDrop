import Crypto
import Foundation
import NIOSSH

/// Identidad que presenta el servidor.
public struct HostKey: Hashable, Sendable, Codable {
    /// `algoritmo base64`, como en `known_hosts`.
    public let openSSH: String

    init(_ key: NIOSSHPublicKey) { openSSH = String(openSSHPublicKey: key) }

    public init(openSSH: String) { self.openSSH = openSSH }

    /// Huella `SHA256:…`, igual que la que muestran `ssh` y `ssh-keygen -l`.
    public var fingerprint: String {
        let parts = openSSH.split(separator: " ")
        let blob = parts.count > 1 ? Data(base64Encoded: String(parts[1])) ?? Data() : Data()
        let hash = Data(SHA256.hash(data: blob)).base64EncodedString()
        return "SHA256:" + hash.trimmingCharacters(in: ["="])
    }
}

/// Decide si se confía en un servidor. Se llama antes de enviar ninguna credencial.
public typealias HostKeyVerifier = @Sendable (HostKey) async -> Bool
