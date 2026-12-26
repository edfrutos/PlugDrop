import AppKit
import SwiftUI
import WordPressAssets

struct AssetsView: View {
    @Environment(AppModel.self) private var model
    let site: Site

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
            if !model.downloads.isEmpty {
                Divider()
                DownloadsPanel()
            }
            Divider()
            footer
        }
        .navigationTitle(site.title)
        .navigationSubtitle(site.host)
        .toolbar {
            Picker("Tipo", selection: $model.kind) {
                Text("Plugins").tag(AssetKind.plugin)
                Text("Temas").tag(AssetKind.theme)
            }
            .pickerStyle(.segmented)
            Button("Actualizar", systemImage: "arrow.clockwise") { model.reload() }
                .keyboardShortcut("r")
                .disabled(model.phase == .loading)
        }
    }

    @ViewBuilder private var content: some View {
        @Bindable var model = model
        switch model.phase {
        case .idle:
            ContentUnavailableView {
                Label("Sin conectar", systemImage: "bolt.horizontal")
            } actions: {
                Button("Conectar") { model.reload() }.buttonStyle(.borderedProminent)
            }
        case .loading:
            ProgressView("Conectando…")
        case .failed(let message):
            ContentUnavailableView {
                Label("No se pudo cargar la lista", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message).textSelection(.enabled)
            } actions: {
                Button("Reintentar") { model.reload() }
                Button("Editar sitio…") { model.editing = site }
            }
        case .loaded where model.assets.isEmpty:
            ContentUnavailableView("No hay nada que descargar", systemImage: "tray")
        case .loaded:
            List(model.assets, id: \.self, selection: $model.selection) { Text($0) }
        }
    }

    private var footer: some View {
        @Bindable var model = model
        return HStack {
            Picker("Formato", selection: $model.format) {
                Text("ZIP").tag(ArchiveFormat.zip)
                Text("TAR.GZ").tag(ArchiveFormat.tarGz)
            }
            .fixedSize()
            Button {
                model.chooseDestination()
            } label: {
                Label(model.destination?.lastPathComponent ?? String(localized: "Elegir carpeta…"), systemImage: "folder")
            }
            .help(model.destination?.path ?? String(localized: "Carpeta de descarga"))
            Spacer()
            if model.isDownloading {
                Button("Cancelar") { model.cancelDownloads() }
            } else {
                Button("Descargar todos") { model.download(model.assets) }
                    .disabled(model.assets.isEmpty)
                Button("Descargar (\(model.selection.count))") {
                    model.download(model.assets.filter(model.selection.contains))
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.selection.isEmpty)
            }
        }
        .padding(10)
    }
}

private struct DownloadsPanel: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List(model.downloads) { download in
            HStack {
                icon(download.status).frame(width: 18)
                Text(download.name)
                Spacer()
                detail(download).foregroundStyle(.secondary).font(.callout)
                if case .done(let url) = download.status {
                    Button("Mostrar en el Finder", systemImage: "magnifyingglass") {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                }
            }
        }
        .frame(height: 160)
    }

    @ViewBuilder private func icon(_ status: AppModel.Download.Status) -> some View {
        switch status {
        case .waiting: Image(systemName: "clock").foregroundStyle(.secondary)
        case .running: ProgressView().controlSize(.small)
        case .cancelled: Image(systemName: "minus.circle").foregroundStyle(.secondary)
        case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .failed: Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
        }
    }

    @ViewBuilder private func detail(_ download: AppModel.Download) -> some View {
        switch download.status {
        case .waiting: Text("En espera")
        case .cancelled: Text("Cancelada")
        case .failed(let message): Text(message).lineLimit(2).help(message)
        case .running, .done: Text(Int64(download.bytes), format: .byteCount(style: .file))
        }
    }
}
