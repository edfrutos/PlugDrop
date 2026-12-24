import Foundation
import SSHTransport

public enum AssetKind: String, CaseIterable, Sendable, Codable {
    case plugin, theme
    var directory: String { rawValue + "s" }
}

public enum ArchiveFormat: String, CaseIterable, Sendable, Codable {
    case zip
    case tarGz = "tar.gz"
}

/// Un WordPress accesible por SSH.
public struct WordPressSite: Sendable {
    public let domain: String
    /// Ruta de `wp-content` en el servidor, con `{domain}` ya sustituido.
    public let contentPath: String
    private let connection: SSHConnection

    public init(connection: SSHConnection, domain: String, contentPath: String) {
        self.connection = connection
        self.domain = domain
        self.contentPath = contentPath.replacingOccurrences(of: "{domain}", with: domain)
    }

    private func directory(_ kind: AssetKind) -> String {
        shellQuoted(contentPath + "/" + kind.directory)
    }

    public func list(_ kind: AssetKind) async throws -> [String] {
        let output = try await connection.output(
            of: "find \(directory(kind)) -maxdepth 1 -mindepth 1 -type d -exec basename {} \\;")
        return output.split(separator: "\n").map(String.init)
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// Descarga un plugin o tema como un único archivo.
    ///
    /// Se escribe en un archivo temporal que solo toma su nombre final si la descarga termina bien.
    /// Si el servidor no tiene `zip`, se usa `.tar.gz`; mira la extensión del resultado.
    @discardableResult
    public func download(
        _ name: String,
        kind: AssetKind,
        format: ArchiveFormat = .zip,
        to folder: URL,
        progress: @Sendable (Int) -> Void = { _ in }
    ) async throws -> URL {
        guard !name.isEmpty, name != ".", name != "..", !name.contains("/") else {
            throw CocoaError(.fileNoSuchFile)
        }
        var format = format
        if format == .zip, try await !hasZip() { format = .tarGz }

        let item = shellQuoted(name)
        let command =
            switch format {
            case .zip: "cd \(directory(kind)) && test -d \(item) && zip -qr - -- \(item)"
            case .tarGz: "cd \(directory(kind)) && test -d \(item) && tar -czf - -- \(item)"
            }

        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let partial = folder.appendingPathComponent(".\(UUID().uuidString).part")
        guard files.createFile(atPath: partial.path, contents: nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        defer { try? files.removeItem(at: partial) }

        let handle = try FileHandle(forWritingTo: partial)
        do {
            var received = 0
            try await connection.run(command) { data in
                try handle.write(contentsOf: data)
                received += data.count
                progress(received)
            }
            try handle.close()
        } catch {
            try? handle.close()
            throw error
        }

        let stamp = Self.stamp(Date())
        let final = folder.appendingPathComponent(
            "\(kind.rawValue)_\(name)_\(domain)_\(stamp).\(format.rawValue)")
        try files.moveItem(at: partial, to: final)
        return final
    }

    private func hasZip() async throws -> Bool {
        do {
            _ = try await connection.output(of: "command -v zip")
            return true
        } catch SSHError.commandFailed {
            return false
        }
    }

    private static func stamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        return formatter.string(from: date)
    }
}

/// Protege un texto para usarlo como un único argumento en la shell remota.
func shellQuoted(_ text: String) -> String {
    "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
}
