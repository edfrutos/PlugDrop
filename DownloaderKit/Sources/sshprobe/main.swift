// Prueba la conexión contra un servidor real, sin necesidad de la app.
import Foundation
import SSHTransport
import WordPressAssets

let usage = """
    USO:
      swift run sshprobe HOST PUERTO USUARIO CLAVE RUTA_WP DOMINIO plugin|theme [NOMBRE CARPETA [zip|tar.gz]]

    Sin NOMBRE, lista los plugins o temas. RUTA_WP puede contener {domain}.
    """

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

let args = Array(CommandLine.arguments.dropFirst())
guard [7, 9, 10].contains(args.count), let port = Int(args[1]), let kind = AssetKind(rawValue: args[6]),
    let format = args.count == 10 ? ArchiveFormat(rawValue: args[9]) : .zip
else { fail(usage) }

func path(_ text: String) -> URL { URL(fileURLWithPath: (text as NSString).expandingTildeInPath) }

do {
    let server = SSHServer(host: args[0], port: port, username: args[2])
    let file = try SSHKeyFile(contentsOf: Data(contentsOf: path(args[3])))
    let passphrase = file.isEncrypted ? getpass("Contraseña de la clave: ").map { String(cString: $0) } : nil
    let key = try file.privateKey(passphrase: passphrase)
    let known = try KnownHosts(file: path("~/.sshprobe/known_hosts.json"))

    let connection = try await SSHConnection.connect(to: server, key: key) { hostKey in
        switch await known.status(of: server, key: hostKey) {
        case .trusted:
            return true
        case .changed(let previous):
            print("⚠️  LA IDENTIDAD DEL SERVIDOR HA CAMBIADO\n   antes: \(previous.fingerprint)\n   ahora: \(hostKey.fingerprint)")
            return false
        case .unknown:
            print("Servidor nuevo. Huella: \(hostKey.fingerprint)\n¿Confiar en él? (s/N) ", terminator: "")
            guard readLine()?.lowercased() == "s" else { return false }
            do { try await known.trust(hostKey, for: server) } catch { print("Aviso: no se pudo recordar (\(error))") }
            return true
        }
    }
    print("✅ Conectado")

    let site = WordPressSite(connection: connection, domain: args[5], contentPath: args[4])
    if args.count == 7 {
        let names = try await site.list(kind)
        names.forEach { print("  \($0)") }
        print("✅ \(names.count) encontrados")
    } else {
        let url = try await site.download(args[7], kind: kind, format: format, to: path(args[8]))
        print("✅ \(url.path)")
    }
    await connection.close()
} catch {
    fail("❌ \(error.localizedDescription)")
}
