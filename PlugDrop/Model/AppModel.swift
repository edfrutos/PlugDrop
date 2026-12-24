import Foundation
import Observation
import SSHTransport
import WordPressAssets

@MainActor
@Observable
final class AppModel {
    enum Phase: Equatable {
        case idle, loading, loaded
        case failed(String)
    }

    struct Download: Identifiable {
        enum Status: Equatable {
            case waiting, running, cancelled
            case done(URL)
            case failed(String)
        }
        let id = UUID()
        let name: String
        var bytes = 0
        var status = Status.waiting
    }

    /// Pregunta pendiente sobre la identidad de un servidor nuevo o cambiado.
    struct HostQuestion: Identifiable {
        let id = UUID()
        let server: SSHServer
        let key: HostKey
        let previous: HostKey?
        fileprivate let answer: CheckedContinuation<Bool, Never>
    }

    private(set) var sites: [Site]
    var selectedSiteID: Site.ID? {
        didSet { if oldValue != selectedSiteID { reset() } }
    }
    var kind = AssetKind.plugin {
        didSet { if oldValue != kind { reload() } }
    }
    var format = ArchiveFormat.zip

    private(set) var phase = Phase.idle
    private(set) var assets: [String] = []
    var selection: Set<String> = []

    private(set) var downloads: [Download] = []
    private(set) var isDownloading = false
    private(set) var destination = FileAccess.savedFolder()

    var editing: Site?
    var errorMessage: String?
    private(set) var hostQuestion: HostQuestion?

    private let store = SiteStore()
    private var knownHosts: KnownHosts?
    private var connection: (site: Site, ssh: SSHConnection)?
    private var loadTask: Task<Void, Never>?
    private var downloadTask: Task<Void, Never>?

    init() {
        sites = store.load()
        selectedSiteID = sites.first?.id
    }

    var selectedSite: Site? { sites.first { $0.id == selectedSiteID } }

    // MARK: - Sitios

    func save(_ site: Site) {
        var updated = sites
        if let index = updated.firstIndex(where: { $0.id == site.id }) {
            updated[index] = site
        } else {
            updated.append(site)
        }
        guard persist(updated) else { return }
        if selectedSiteID == site.id { reset() } else { selectedSiteID = site.id }
    }

    func delete(_ site: Site) {
        guard persist(sites.filter { $0.id != site.id }) else { return }
        if selectedSiteID == site.id { selectedSiteID = sites.first?.id }
    }

    private func persist(_ updated: [Site]) -> Bool {
        do {
            try store.save(updated)
            sites = updated
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    private func reset() {
        loadTask?.cancel()
        answerHostQuestion(false)
        connection = nil
        assets = []
        selection = []
        phase = .idle
    }

    // MARK: - Conexión

    private func connect(to site: Site) async throws -> SSHConnection {
        if let connection, connection.site == site, connection.ssh.isConnected { return connection.ssh }
        guard let bookmark = site.keyBookmark else { throw CocoaError(.fileNoSuchFile) }

        let key = try SSHPrivateKey(contentsOf: FileAccess.readKey(bookmark))
        let known = try knownHosts ?? KnownHosts(file: SiteStore.folder.appending(path: "known_hosts.json"))
        knownHosts = known
        let server = site.server

        let ssh = try await SSHConnection.connect(to: server, key: key) { [weak self] hostKey in
            let previous: HostKey?
            switch await known.status(of: server, key: hostKey) {
            case .trusted: return true
            case .unknown: previous = nil
            case .changed(let old): previous = old
            }
            guard let self, await self.ask(server: server, key: hostKey, previous: previous) else { return false }
            do {
                try await known.trust(hostKey, for: server)
                return true
            } catch {
                return false
            }
        }
        if selectedSite == site { connection = (site, ssh) }
        return ssh
    }

    private func ask(server: SSHServer, key: HostKey, previous: HostKey?) async -> Bool {
        answerHostQuestion(false)
        return await withCheckedContinuation {
            hostQuestion = HostQuestion(server: server, key: key, previous: previous, answer: $0)
        }
    }

    func answerHostQuestion(_ trusted: Bool) {
        guard let question = hostQuestion else { return }
        hostQuestion = nil
        question.answer.resume(returning: trusted)
    }

    // MARK: - Listado

    func reload() {
        loadTask?.cancel()
        assets = []
        selection = []
        guard let site = selectedSite else {
            phase = .idle
            return
        }
        phase = .loading
        let kind = self.kind
        loadTask = Task {
            do {
                let ssh = try await connect(to: site)
                let names = try await WordPressSite(
                    connection: ssh, domain: site.domain, contentPath: site.contentPath
                ).list(kind)
                try Task.checkCancellation()
                assets = names
                phase = .loaded
            } catch {
                if !Task.isCancelled { phase = .failed(error.localizedDescription) }
            }
        }
    }

    // MARK: - Descargas

    func chooseDestination() {
        if let url = FileAccess.chooseFolder() { destination = url }
    }

    func download(_ names: [String]) {
        guard !isDownloading, !names.isEmpty, let site = selectedSite else { return }
        if destination == nil { chooseDestination() }
        guard let folder = destination else { return }

        let kind = self.kind, format = self.format
        downloads = names.map { Download(name: $0) }
        isDownloading = true
        downloadTask = Task {
            let scoped = folder.startAccessingSecurityScopedResource()
            defer {
                if scoped { folder.stopAccessingSecurityScopedResource() }
                isDownloading = false
            }
            do {
                for download in downloads {
                    try Task.checkCancellation()
                    let ssh = try await connect(to: site)
                    let wordPress = WordPressSite(
                        connection: ssh, domain: site.domain, contentPath: site.contentPath)
                    update(download.id) { $0.status = .running }
                    do {
                        let url = try await fetch(download, from: wordPress, kind: kind, format: format, to: folder)
                        update(download.id) { $0.status = .done(url) }
                    } catch {
                        try Task.checkCancellation()
                        update(download.id) { $0.status = .failed(error.localizedDescription) }
                    }
                }
            } catch {
                let rest: Download.Status =
                    Task.isCancelled ? .cancelled : .failed(error.localizedDescription)
                for download in downloads where download.status == .waiting || download.status == .running {
                    update(download.id) { $0.status = rest }
                }
            }
        }
    }

    func cancelDownloads() {
        downloadTask?.cancel()
        answerHostQuestion(false)
    }

    private func fetch(
        _ download: Download, from site: WordPressSite, kind: AssetKind, format: ArchiveFormat, to folder: URL
    ) async throws -> URL {
        // Solo interesa el último valor, y no más de diez veces por segundo
        let (progress, report) = AsyncStream.makeStream(of: Int.self, bufferingPolicy: .bufferingNewest(1))
        let watcher = Task {
            for await bytes in progress {
                update(download.id) { $0.bytes = bytes }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
        defer {
            report.finish()
            watcher.cancel()
        }
        let url = try await site.download(download.name, kind: kind, format: format, to: folder) {
            report.yield($0)
        }
        let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize
        update(download.id) { $0.bytes = size ?? $0.bytes }
        return url
    }

    private func update(_ id: Download.ID, _ change: (inout Download) -> Void) {
        guard let index = downloads.firstIndex(where: { $0.id == id }) else { return }
        change(&downloads[index])
    }
}
