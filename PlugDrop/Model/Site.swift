import Foundation
import SSHTransport

/// Un WordPress en un servidor, con lo necesario para conectar.
struct Site: Identifiable, Hashable, Codable, Sendable {
    var id = UUID()
    var name = ""
    var host = ""
    var port = 22
    var username = "root"
    var domain = ""
    var contentPath = "/var/www/vhosts/{domain}/httpdocs/wp-content"
    /// Permiso del sandbox para volver a leer la clave. La clave en sí nunca se copia.
    var keyBookmark: Data?
    var keyName = ""
    /// Huella de la clave, para saber qué contraseñas del llavero siguen en uso.
    var keyFingerprint: String?

    var title: String { name.isEmpty ? domain : name }

    var server: SSHServer { SSHServer(host: host, port: port, username: username) }

    var isComplete: Bool {
        !host.isEmpty && (1...65535).contains(port) && !username.isEmpty && !domain.isEmpty
            && contentPath.hasPrefix("/") && keyBookmark != nil
    }
}

/// Guarda los sitios en un JSON dentro del contenedor de la app.
struct SiteStore {
    static let folder = URL.applicationSupportDirectory.appending(path: "PlugDrop")
    private let file = folder.appending(path: "sites.json")

    func load() -> [Site] {
        guard let data = try? Data(contentsOf: file) else { return [] }
        if let sites = try? JSONDecoder().decode([Site].self, from: data) { return sites }
        // Ilegible: se aparta en lugar de sobrescribirlo al guardar
        try? FileManager.default.moveItem(at: file, to: file.appendingPathExtension("\(UUID()).bak"))
        return []
    }

    func save(_ sites: [Site]) throws {
        try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(sites).write(to: file, options: .atomic)
    }
}
