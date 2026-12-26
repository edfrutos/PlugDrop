import Foundation
import Testing

@testable import SSHTransport
@testable import WordPressAssets

@Test func comillasDeShell() {
    #expect(shellQuoted("a b") == "'a b'")
    #expect(shellQuoted("x'; rm -rf /; '") == #"'x'\''; rm -rf /; '\'''"#)
}

@Test func mensajesConDatos() {
    #expect(SSHError.unsupportedKeyType("RSA").errorDescription == "Tipo de clave no admitido: RSA. Usa una clave Ed25519 o ECDSA.")
    #expect(SSHError.commandFailed(status: 3, message: "").errorDescription == "El comando falló con código 3.")
}

@Test func clavesNoValidas() {
    #expect(throws: SSHError.invalidPrivateKey) { try SSHPrivateKey(openSSH: "hola") }
    #expect(throws: SSHError.unsupportedKeyType("RSA")) {
        try SSHPrivateKey(openSSH: "-----BEGIN RSA PRIVATE KEY-----\nAA==\n-----END RSA PRIVATE KEY-----")
    }
    // Truncada: longitudes que apuntan fuera de los datos
    let blob = Data("openssh-key-v1\0".utf8 + [0xFF, 0xFF, 0xFF, 0xFF, 1]).base64EncodedString()
    #expect(throws: SSHError.invalidPrivateKey) {
        try SSHPrivateKey(
            openSSH: "-----BEGIN OPENSSH PRIVATE KEY-----\n\(blob)\n-----END OPENSSH PRIVATE KEY-----")
    }
}

@Test func servidoresConocidos() async throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID())/hosts.json")
    let server = SSHServer(host: "Ejemplo.com", port: 22, username: "a")
    let one = HostKey(openSSH: "ssh-ed25519 AAAA"), two = HostKey(openSSH: "ssh-ed25519 BBBB")

    let store = try KnownHosts(file: file)
    #expect(await store.status(of: server, key: one) == .unknown)
    try await store.trust(one, for: server)

    let reloaded = try KnownHosts(file: file)
    #expect(await reloaded.status(of: .init(host: "ejemplo.com", username: "b"), key: one) == .trusted)
    #expect(await reloaded.status(of: server, key: two) == .changed(previous: one))
    #expect(await reloaded.status(of: .init(host: "ejemplo.com", port: 23, username: "a"), key: one) == .unknown)

    try Data("roto".utf8).write(to: file)
    #expect(throws: (any Error).self) { try KnownHosts(file: file) }
}
