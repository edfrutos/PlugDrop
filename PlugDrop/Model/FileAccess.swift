import AppKit

/// Selección de archivos y permisos persistentes del sandbox.
@MainActor
enum FileAccess {
    /// El usuario elige su clave SSH. Devuelve el permiso y el nombre del archivo.
    static func chooseKey() throws -> (bookmark: Data, name: String)? {
        let panel = NSOpenPanel()
        panel.message = String(localized: "Elige tu clave privada SSH (el archivo sin .pub)")
        panel.prompt = String(localized: "Elegir")
        panel.showsHiddenFiles = true
        // En el sandbox, la carpeta de inicio es la del contenedor; esta es la real
        if let home = getpwuid(getuid())?.pointee.pw_dir {
            panel.directoryURL = URL(filePath: String(cString: home)).appending(path: ".ssh")
        }
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        let bookmark = try url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess])
        return (bookmark, url.lastPathComponent)
    }

    static func readKey(_ bookmark: Data) throws -> Data {
        var stale = false
        let url = try URL(resolvingBookmarkData: bookmark, options: .withSecurityScope, bookmarkDataIsStale: &stale)
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return try Data(contentsOf: url)
    }

    private static let folderKey = "destinationBookmark"

    static func savedFolder() -> URL? {
        guard let data = UserDefaults.standard.data(forKey: folderKey) else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: .withSecurityScope, bookmarkDataIsStale: &stale)
        else { return nil }
        return url
    }

    static func chooseFolder() -> URL? {
        let panel = NSOpenPanel()
        panel.message = String(localized: "Elige dónde guardar las descargas")
        panel.prompt = String(localized: "Elegir")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        if let data = try? url.bookmarkData(options: .withSecurityScope) {
            UserDefaults.standard.set(data, forKey: folderKey)
        }
        return url
    }
}
