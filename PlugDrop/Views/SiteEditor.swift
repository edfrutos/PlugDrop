import SSHTransport
import SwiftUI

struct SiteEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var site: Site
    @State private var keyError: String?
    @State private var keyIsProtected = false

    private static let paths = [
        ("Plesk", "/var/www/vhosts/{domain}/httpdocs/wp-content"),
        ("cPanel", "/home/usuario/public_html/wp-content"),
        ("VPS", "/var/www/html/{domain}/wp-content"),
    ]

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section("Sitio") {
                    TextField("Nombre", text: $site.name, prompt: Text("Opcional"))
                    TextField("Dominio", text: $site.domain, prompt: Text("midominio.com"))
                }
                Section("Servidor") {
                    TextField("Host o IP", text: $site.host)
                    TextField("Puerto", value: $site.port, format: .number.grouping(.never))
                    TextField("Usuario", text: $site.username)
                    LabeledContent("Clave SSH") {
                        HStack {
                            Text(site.keyName.isEmpty ? String(localized: "Sin elegir") : site.keyName)
                                .foregroundStyle(.secondary)
                            Button("Elegir…", action: chooseKey)
                        }
                    }
                    if keyIsProtected {
                        Text("Clave protegida: se te pedirá la contraseña al conectar.")
                            .foregroundStyle(.secondary).font(.callout)
                    }
                    if let keyError {
                        Text(keyError).foregroundStyle(.red).font(.callout)
                    }
                }
                Section {
                    TextField("Ruta de wp-content", text: $site.contentPath)
                    Menu("Rutas habituales") {
                        ForEach(Self.paths, id: \.0) { name, path in
                            Button(name) { site.contentPath = path }
                        }
                    }
                } footer: {
                    Text("{domain} se sustituye por el dominio.").foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("Cancelar", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Guardar") {
                    model.save(trimmed)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!trimmed.isComplete)
            }
            .padding()
        }
        .frame(width: 480, height: 520)
    }

    private var trimmed: Site {
        var copy = site
        for field in [\Site.name, \.domain, \.host, \.username, \.contentPath] {
            copy[keyPath: field] = copy[keyPath: field].trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return copy
    }

    /// Comprueba la clave al elegirla, para no descubrir el problema al conectar.
    private func chooseKey() {
        do {
            guard let (bookmark, name) = try FileAccess.chooseKey() else { return }
            let file = try SSHKeyFile(contentsOf: FileAccess.readKey(bookmark))
            if !file.isEncrypted { _ = try file.privateKey() }
            site.keyBookmark = bookmark
            site.keyName = name
            site.keyFingerprint = file.fingerprint
            keyIsProtected = file.isEncrypted
            keyError = nil
        } catch {
            keyError = error.localizedDescription
        }
    }
}
