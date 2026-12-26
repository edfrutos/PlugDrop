import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            SiteList()
                .navigationSplitViewColumnWidth(min: 180, ideal: 220)
        } detail: {
            if let site = model.selectedSite {
                AssetsView(site: site)
            } else {
                ContentUnavailableView {
                    Label("Añade tu primer sitio", systemImage: "server.rack")
                } description: {
                    Text("Necesitas acceso SSH al servidor con una clave privada.")
                } actions: {
                    Button("Nuevo sitio…") { model.editing = Site() }
                }
            }
        }
        .sheet(item: $model.editing) { SiteEditor(site: $0) }
        .alert(
            "Algo ha fallado",
            isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })
        ) {
        } message: {
            Text(model.errorMessage ?? "")
        }
        .modifier(HostQuestionAlert())
        .background {
            // En su propia vista, para no competir con la hoja del editor
            Color.clear.sheet(
                item: Binding(get: { model.passphraseQuestion }, set: { if $0 == nil { model.cancelPassphrase() } })
            ) { PassphraseSheet(question: $0) }
        }
    }
}

private struct SiteList: View {
    @Environment(AppModel.self) private var model
    @State private var deleting: Site?

    var body: some View {
        @Bindable var model = model
        List(model.sites, selection: $model.selectedSiteID) { site in
            VStack(alignment: .leading) {
                Text(site.title)
                Text(site.host).font(.caption).foregroundStyle(.secondary)
            }
            .contextMenu {
                Button("Editar…") { model.editing = site }
                Button("Duplicar…") {
                    var copy = site
                    copy.id = UUID()
                    copy.name = ""
                    copy.domain = ""
                    model.editing = copy
                }
                Divider()
                Button("Eliminar…", role: .destructive) { deleting = site }
            }
        }
        .toolbar {
            Button("Nuevo sitio", systemImage: "plus") { model.editing = Site() }
        }
        .confirmationDialog(
            "¿Eliminar «\(deleting?.title ?? "")»?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            presenting: deleting
        ) { site in
            Button("Eliminar", role: .destructive) { model.delete(site) }
        } message: { _ in
            Text("Solo se borra de PlugDrop. No cambia nada en el servidor.")
        }
    }
}

/// Pide confirmar la identidad del servidor antes de enviarle ninguna credencial.
private struct HostQuestionAlert: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        let changed = model.hostQuestion?.previous != nil
        content.alert(
            changed ? "La identidad del servidor ha cambiado" : "¿Confías en este servidor?",
            // Solo se cierra al responder: así un cierre automático no cuenta como respuesta
            isPresented: Binding(get: { model.hostQuestion != nil }, set: { _ in }),
            presenting: model.hostQuestion
        ) { question in
            Button("Cancelar", role: .cancel) { model.answerHostQuestion(false) }
            if question.previous == nil {
                Button("Confiar") { model.answerHostQuestion(true) }
            } else {
                Button("Confiar en la nueva", role: .destructive) { model.answerHostQuestion(true) }
            }
        } message: { question in
            if let previous = question.previous {
                Text("""
                    \(question.server.host) no presenta la identidad de siempre. Puede que lo hayan \
                    reinstalado, o que alguien esté suplantándolo. Continúa solo si conoces el motivo.

                    Antes: \(breakable(previous.fingerprint))
                    Ahora: \(breakable(question.key.fingerprint))
                    """)
            } else {
                Text("""
                    Es la primera vez que conectas con \(question.server.host). Si puedes, comprueba que su huella es:

                    \(breakable(question.key.fingerprint))
                    """)
            }
        }
    }
}

/// Permite cortar la huella en cualquier punto; si no, macOS puede añadirle un guion al partirla.
private func breakable(_ fingerprint: String) -> String {
    fingerprint.map(String.init).joined(separator: "\u{200B}")
}
