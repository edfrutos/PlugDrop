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

    /// Contraseña pendiente para leer una clave protegida.
    struct PassphraseQuestion: Identifiable {
        let id = UUID()
        let keyName: String
        /// Solo si al borrar el sitio se sabrá qué contraseña quitar del llavero.
        let canRemember: Bool
        fileprivate let file: SSHKeyFile
        fileprivate let answer: CheckedContinuation<SSHPrivateKey?, Never>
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
    private(set) var passphraseQuestion: PassphraseQuestion?

    private let store = SiteStore()
    private var knownHosts: KnownHosts?
    private var connection: (site: Site, ssh: SSHConnection)?
    /// Claves protegidas ya abiertas, por huella. Solo en memoria, hasta cerrar la app.
    private var unlockedKeys: [String: SSHPrivateKey] = [:]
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
            let unused = Set(sites.compactMap(\.keyFingerprint)).subtracting(updated.compactMap(\.keyFingerprint))
            for fingerprint in unused {
                unlockedKeys[fingerprint] = nil
                Keychain.delete(fingerprint)
            }
            sites = updated
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    private func reset() {
        loadTask?.cancel()
        abandonQuestions()
        connection = nil
        assets = []
        selection = []
        phase = .idle
    }

    // MARK: - Conexión

    private func connect(to site: Site) async throws -> SSHConnection {
        if let connection, connection.site == site, connection.ssh.isConnected { return connection.ssh }
        let key = try await privateKey(for: site)
        try Task.checkCancellation()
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

    private func privateKey(for site: Site) async throws -> SSHPrivateKey {
        guard let bookmark = site.keyBookmark else { throw CocoaError(.fileNoSuchFile) }
        let file = try SSHKeyFile(contentsOf: FileAccess.readKey(bookmark))
        guard file.isEncrypted else { return try file.privateKey() }
        if let key = unlockedKeys[file.fingerprint] { return key }

        if let saved = Keychain.passphrase(for: file.fingerprint),
            let key = try? await Self.unlock(file, with: saved)
        {
            unlockedKeys[file.fingerprint] = key
            return key
        }
        try Task.checkCancellation()
        cancelPassphrase()
        let key = await withCheckedContinuation {
            passphraseQuestion = PassphraseQuestion(
                keyName: site.keyName, canRemember: site.keyFingerprint == file.fingerprint, file: file, answer: $0)
        }
        guard let key else { throw SSHError.encryptedPrivateKey }
        return key
    }

    /// Fuera del hilo principal: descifrar la clave es lento a propósito.
    private static func unlock(_ file: SSHKeyFile, with passphrase: String) async throws -> SSHPrivateKey {
        try await Task.detached { try file.privateKey(passphrase: passphrase) }.value
    }

    /// Devuelve el mensaje de error, o `nil` si la contraseña abre la clave.
    func submitPassphrase(_ passphrase: String, for question: PassphraseQuestion, remember: Bool) async -> String? {
        let key: SSHPrivateKey
        do {
            key = try await Self.unlock(question.file, with: passphrase)
        } catch {
            return error.localizedDescription
        }
        // Puede haberse cancelado mientras se descifraba
        guard passphraseQuestion?.id == question.id else { return nil }
        let fingerprint = question.file.fingerprint
        unlockedKeys[fingerprint] = key
        if remember {
            do { try Keychain.save(passphrase, for: fingerprint) } catch {
                errorMessage = String(
                    localized: "No se pudo guardar la contraseña en el llavero. \(error.localizedDescription)")
            }
        } else {
            Keychain.delete(fingerprint)
        }
        passphraseQuestion = nil
        question.answer.resume(returning: key)
        return nil
    }

    func cancelPassphrase() {
        guard let question = passphraseQuestion else { return }
        passphraseQuestion = nil
        question.answer.resume(returning: nil)
    }

    private func abandonQuestions() {
        answerHostQuestion(false)
        cancelPassphrase()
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
        abandonQuestions()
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
