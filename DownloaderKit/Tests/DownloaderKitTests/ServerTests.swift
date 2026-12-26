// Pruebas contra un sshd real. Lánzalas con Scripts/test.sh, que prepara el servidor.
import Foundation
import Testing

@testable import SSHTransport
@testable import WordPressAssets

private let env = ProcessInfo.processInfo.environment
private let root = env["SSH_TEST_DIR"].map { URL(fileURLWithPath: $0) }

@Suite(.enabled(if: root != nil), .timeLimit(.minutes(1)))
struct ServerTests {
    let dir = root!
    let server = SSHServer(host: "127.0.0.1", port: Int(env["SSH_TEST_PORT"] ?? "")!, username: env["SSH_TEST_USER"]!)

    func key(_ name: String = "ed25519") throws -> SSHPrivateKey {
        try SSHPrivateKey(contentsOf: Data(contentsOf: dir.appendingPathComponent(name)))
    }

    func keyFile(_ name: String) throws -> SSHKeyFile {
        try SSHKeyFile(contentsOf: Data(contentsOf: dir.appendingPathComponent(name)))
    }

    func connect(_ name: String = "ed25519") async throws -> SSHConnection {
        try await .connect(to: server, key: key(name)) { _ in true }
    }

    func site(_ connection: SSHConnection) -> WordPressSite {
        .init(connection: connection, domain: "prueba.com", contentPath: dir.path + "/www/{domain}/wp-content")
    }

    func temporaryFolder() -> URL { dir.appendingPathComponent("out-\(UUID())") }

    func sh(_ command: String) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", command]
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }

    @Test(arguments: ["ed25519", "ecdsa256", "ecdsa384", "ecdsa521"])
    func conectaConCadaTipoDeClave(_ name: String) async throws {
        let expected = try String(contentsOf: dir.appendingPathComponent(name + ".pub"), encoding: .utf8)
        #expect(try expected.hasPrefix(key(name).publicKey))
        let connection = try await connect(name)
        #expect(try await connection.output(of: "echo hola") == "hola\n")
        await connection.close()
    }

    @Test func rechazaClavesNoAdmitidas() {
        #expect(throws: SSHError.unsupportedKeyType("RSA")) { try key("rsa") }
        // Se detectan antes de pedir la contraseña
        #expect(throws: SSHError.unsupportedKeyType("RSA")) { try keyFile("rsa-cifrada") }
        #expect(throws: SSHError.unsupportedKeyCipher("aes256-gcm@openssh.com")) {
            try keyFile("aes256-gcm@openssh.com")
        }
    }

    @Test(arguments: ["aes256-ctr", "aes128-ctr", "aes256-cbc", "ecdsa-cifrada"])
    func clavesConContraseña(_ name: String) throws {
        let file = try keyFile(name)
        #expect(file.isEncrypted)
        let expected = try String(contentsOf: dir.appendingPathComponent(name + ".pub"), encoding: .utf8)
        #expect(try expected.hasPrefix(file.privateKey(passphrase: "contraseña").publicKey))
        #expect(throws: SSHError.wrongPassphrase) { try file.privateKey(passphrase: "otra") }
        #expect(throws: SSHError.wrongPassphrase) { try file.privateKey(passphrase: "") }
        #expect(throws: SSHError.encryptedPrivateKey) { try file.privateKey() }
    }

    @Test func conectaConClaveConContraseña() async throws {
        let key = try keyFile("aes256-ctr").privateKey(passphrase: "contraseña")
        let connection = try await SSHConnection.connect(to: server, key: key) { _ in true }
        #expect(try await connection.output(of: "echo hola") == "hola\n")
        await connection.close()
    }

    @Test func claveNoAutorizada() async {
        await #expect(throws: SSHError.authenticationFailed) { try await connect("intrusa") }
    }

    @Test func huellaDelServidor() async throws {
        let seen = Box<HostKey?>(nil)
        await #expect(throws: SSHError.hostKeyRejected) {
            try await SSHConnection.connect(to: server, key: key()) {
                seen.value = $0
                return false
            }
        }
        let expected = try String(contentsOf: dir.appendingPathComponent("host.fingerprint"), encoding: .utf8)
        #expect(seen.value?.fingerprint == expected.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    @Test func esperaAlUsuarioSinCaducar() async throws {
        let connection = try await SSHConnection.connect(to: server, key: key(), timeout: .seconds(1)) { _ in
            try? await Task.sleep(for: .seconds(2))
            return true
        }
        #expect(try await connection.output(of: "echo ok") == "ok\n")
    }

    @Test func erroresDeConexion() async throws {
        var closed = server
        closed.port = 1
        do {
            _ = try await SSHConnection.connect(to: closed, key: key()) { _ in true }
            Issue.record("debía fallar")
        } catch SSHError.connectionFailed {}

        var mute = server
        mute.port = Int(env["SSH_TEST_MUTE_PORT"]!)!
        await #expect(throws: SSHError.timedOut) {
            try await SSHConnection.connect(to: mute, key: key(), timeout: .seconds(1)) { _ in true }
        }
    }

    @Test func resuelveNombresConIPv4eIPv6() async throws {
        var local = server
        local.host = "localhost"
        let connection = try await SSHConnection.connect(to: local, key: key()) { _ in true }
        #expect(try await connection.output(of: "echo ok") == "ok\n")
    }

    @Test func errorDelComando() async throws {
        let connection = try await connect()
        await #expect(throws: SSHError.commandFailed(status: 3, message: "vaya")) {
            try await connection.output(of: "echo salida; echo vaya >&2; exit 3")
        }
        // La conexión sigue sirviendo, y la entrada estándar está cerrada
        #expect(try await connection.output(of: "cat; echo fin") == "fin\n")
    }

    @Test func comandosRapidosYSimultaneos() async throws {
        let connection = try await connect()
        for _ in 0..<30 { try await connection.run("true") { _ in } }
        try await withThrowingTaskGroup(of: Void.self) { group in
            for index in 0..<8 {
                group.addTask {
                    let output = try await connection.output(of: "sleep 0.1; echo \(index)")
                    #expect(output == "\(index)\n")
                }
            }
            try await group.waitForAll()
        }
    }

    @Test func salidaGrandeConConsumidorLento() async throws {
        let connection = try await connect()
        var total = 0, first = true
        try await connection.run("head -c 200000000 /dev/zero") {
            if first { try await Task.sleep(for: .milliseconds(500)); first = false }
            total += $0.count
        }
        #expect(total == 200_000_000)
    }

    @Test func cancelar() async throws {
        let connection = try await connect()
        let task = Task { try await connection.run("sleep 30") { _ in } }
        try await Task.sleep(for: .milliseconds(300))
        let start = ContinuousClock.now
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(ContinuousClock.now - start < .seconds(2))
        #expect(try await connection.output(of: "echo ok") == "ok\n")
    }

    @Test func errorLocalDetieneElComando() async throws {
        let connection = try await connect()
        let start = ContinuousClock.now
        await #expect(throws: CocoaError.self) {  // p. ej. disco lleno
            try await connection.run("echo x; sleep 30") { _ in throw CocoaError(.fileWriteOutOfSpace) }
        }
        #expect(ContinuousClock.now - start < .seconds(2))
    }

    @Test func cancelarDescargaNoDejaRestos() async throws {
        let folder = temporaryFolder(), site = site(try await connect())
        let task = Task {
            try await site.download("woo", kind: .plugin, to: folder) { _ in withUnsafeCurrentTask { $0?.cancel() } }
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }

    @Test func conexionCortadaAMediaDescarga() async throws {
        let connection = try await connect()
        await #expect(throws: SSHError.connectionLost) {
            // Mata el proceso sshd que atiende esta sesión
            try await connection.run("echo datos; sleep 0.3; kill -9 $PPID; sleep 5") { _ in }
        }
        await #expect(throws: SSHError.connectionLost) { try await connection.output(of: "true") }
    }

    @Test func lista() async throws {
        let site = site(try await connect())
        #expect(try await site.list(.plugin) == ["-raro", "con 'comillas' y $HOME", "woo"])
        #expect(try await site.list(.theme) == ["astra"])
    }

    @Test func rutaInexistenteEsUnError() async throws {
        let site = WordPressSite(connection: try await connect(), domain: "x", contentPath: "/no/existe")
        do {
            _ = try await site.list(.plugin)
            Issue.record("debía fallar")
        } catch SSHError.commandFailed(let status, let message) {
            #expect(status != 0 && message.contains("/no/existe"))
        }
    }

    @Test(arguments: ArchiveFormat.allCases, ["-raro", "con 'comillas' y $HOME", "woo"])
    func descarga(_ format: ArchiveFormat, _ name: String) async throws {
        let folder = temporaryFolder(), seen = Box(0)
        let file = try await site(connect()).download(name, kind: .plugin, format: format, to: folder) { seen.value = $0 }
        #expect(file.lastPathComponent.hasSuffix("." + format.rawValue))
        #expect(try Data(contentsOf: file).count == seen.value)
        let unpack = format == .zip ? "unzip -q" : "tar -xzf"
        #expect(try sh("cd \(shellQuoted(folder.path)) && mkdir x && cd x && \(unpack) \(shellQuoted(file.path)) && diff -r . \(shellQuoted(dir.path + "/unpacked/" + name))") == 0)
    }

    @Test func descargaFallidaNoDejaRestos() async throws {
        let folder = temporaryFolder(), site = site(try await connect())
        await #expect(throws: SSHError.self) { try await site.download("no-existe", kind: .plugin, to: folder) }
        await #expect(throws: CocoaError.self) { try await site.download("../themes", kind: .plugin, to: folder) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }
}

private final class Box<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value
    init(_ value: Value) { stored = value }
    var value: Value {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}
