import Foundation

/// Servidores en los que el usuario ya ha confiado, guardados en un archivo JSON propio de la app.
public actor KnownHosts {
    public enum Status: Equatable, Sendable {
        case trusted
        case unknown
        /// La identidad no coincide con la guardada: servidor reinstalado o posible suplantación.
        case changed(previous: HostKey)
    }

    private let file: URL
    private var hosts: [String: HostKey]

    /// Un archivo ilegible lanza un error: ignorarlo haría pasar por nuevo un servidor cambiado.
    public init(file: URL) throws {
        self.file = file
        hosts = FileManager.default.fileExists(atPath: file.path)
            ? try JSONDecoder().decode([String: HostKey].self, from: Data(contentsOf: file))
            : [:]
    }

    public func status(of server: SSHServer, key: HostKey) -> Status {
        guard let saved = hosts[Self.id(server)] else { return .unknown }
        return saved == key ? .trusted : .changed(previous: saved)
    }

    public func trust(_ key: HostKey, for server: SSHServer) throws {
        var updated = hosts
        updated[Self.id(server)] = key
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(updated).write(to: file, options: .atomic)
        hosts = updated
    }

    private static func id(_ server: SSHServer) -> String {
        "[\(server.host.lowercased())]:\(server.port)"
    }
}
