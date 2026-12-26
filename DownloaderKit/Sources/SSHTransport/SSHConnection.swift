import Foundation
import NIOConcurrencyHelpers
import NIOCore
import NIOPosix
import NIOSSH

public struct SSHServer: Hashable, Sendable, Codable {
    public var host: String
    public var port: Int
    public var username: String

    public init(host: String, port: Int = 22, username: String) {
        self.host = host
        self.port = port
        self.username = username
    }
}

/// Conexión SSH autenticada. Cada comando abre su propio canal, así que admite varios a la vez.
public final class SSHConnection: Sendable {
    private let channel: any Channel

    private init(channel: any Channel) { self.channel = channel }

    deinit { channel.close(promise: nil) }

    /// Conecta y autentica.
    ///
    /// `timeout` se aplica por separado a la conexión TCP, a la negociación y a la autenticación,
    /// y no corre mientras `verifyHostKey` espera la respuesta del usuario.
    public static func connect(
        to server: SSHServer,
        key: SSHPrivateKey,
        timeout: Duration = .seconds(15),
        verifyHostKey: @escaping HostKeyVerifier
    ) async throws -> SSHConnection {
        let limit = TimeAmount.nanoseconds(Int64(timeout / .nanoseconds(1)))
        let loop = MultiThreadedEventLoopGroup.singleton.next()

        let bootstrap = ClientBootstrap(group: loop)
            .connectTimeout(limit)
            .channelOption(ChannelOptions.socketOption(.so_keepalive), value: 1)
            .channelInitializer { channel in
                channel.eventLoop.makeCompletedFuture {
                    let gate = HandshakeHandler(ready: channel.eventLoop.makePromise(), limit: limit)
                    let config = SSHClientConfiguration(
                        userAuthDelegate: SingleKeyAuth(username: server.username, key: key),
                        serverAuthDelegate: HostKeyCheck(
                            verify: verifyHostKey,
                            pause: { gate.pauseTimer() },
                            resume: { gate.startTimer() }
                        )
                    )
                    let ssh = NIOSSHHandler(
                        role: .client(config),
                        allocator: channel.allocator,
                        inboundChildChannelInitializer: nil
                    )
                    try channel.pipeline.syncOperations.addHandlers([ssh, gate])
                }
            }

        let channel: any Channel
        let handshake: EventLoopFuture<Void>
        do {
            // Con IPv4 e IPv6 puede haber varios intentos: solo cuenta el canal que ganó. Hay que tomar
            // su resultado aquí, en el event loop: después el servidor ya puede haber cerrado el canal.
            (channel, handshake) = try await bootstrap.connect(host: server.host, port: server.port)
                .flatMapThrowing { channel in
                    (channel, try channel.pipeline.syncOperations.handler(type: HandshakeHandler.self).outcome)
                }.get()
        } catch {
            throw connectError(error)
        }

        return try await withTaskCancellationHandler {
            do {
                try await handshake.get()
                try Task.checkCancellation()
            } catch {
                channel.close(promise: nil)
                if Task.isCancelled { throw CancellationError() }
                throw error as? SSHError ?? SSHError.connectionFailed("\(error)")
            }
            return SSHConnection(channel: channel)
        } onCancel: {
            channel.close(promise: nil)
        }
    }

    private static func connectError(_ error: any Error) -> SSHError {
        if case ChannelError.connectTimeout = error { return .timedOut }
        if let error = error as? NIOConnectionError {
            if error.connectionErrors.contains(where: {
                if case ChannelError.connectTimeout = $0.error { true } else { false }
            }) {
                return .timedOut
            }
            if let first = error.connectionErrors.first {
                return .connectionFailed((first.error as? IOError)?.description ?? "\(first.error)")
            }
            return .connectionFailed(localized("no se encontró el servidor %@", error.host))
        }
        return .connectionFailed((error as? IOError)?.description ?? "\(error)")
    }

    /// Falso en cuanto se sabe que la conexión se ha cerrado.
    public var isConnected: Bool { channel.isActive }

    public func close() async {
        try? await channel.close().get()
    }

    /// Ejecuta un comando y entrega su salida por fragmentos, al ritmo que `onOutput` la consume.
    ///
    /// Solo termina bien si el servidor confirma código de salida 0: una conexión cortada a medias
    /// siempre es un error, nunca una salida incompleta que parezca correcta.
    public func run(
        _ command: String,
        onOutput: (Data) async throws -> Void
    ) async throws {
        guard channel.isActive else { throw SSHError.connectionLost }
        let result = CommandResult()
        let (child, io) = try await openChannel(command: command, result: result)
        // Se cumple al cerrarse el canal o al cancelar, lo que ocurra antes
        let closed = child.eventLoop.makePromise(of: Void.self)
        child.closeFuture.cascade(to: closed)

        try await withTaskCancellationHandler {
            do {
                try await io.executeThenClose { inbound, outbound in
                    outbound.finish()  // sin entrada estándar, como `ssh -n`
                    for try await buffer in inbound {
                        try await onOutput(Data(buffer.readableBytesView))
                    }
                    try Task.checkCancellation()
                    // El código de salida puede llegar después del último dato
                    try await closed.futureResult.get()
                }
            } catch {
                try Task.checkCancellation()
                if let failure = result.failure { throw failure }
                if error is ChannelError || error is NIOSSHError || error is IOError {
                    throw SSHError.connectionLost
                }
                throw error
            }
        } onCancel: {
            closed.fail(CancellationError())
        }

        try Task.checkCancellation()
        try result.check()
    }

    /// Ejecuta un comando y devuelve su salida completa como texto.
    public func output(of command: String, limit: Int = 4 << 20) async throws -> String {
        var data = Data()
        try await run(command) {
            data.append($0)
            if data.count > limit { throw SSHError.outputTooLarge }
        }
        return String(decoding: data, as: UTF8.self)
    }

    private typealias ChildIO = NIOAsyncChannel<ByteBuffer, SSHChannelData>

    private func openChannel(
        command: String, result: CommandResult
    ) async throws -> (any Channel, ChildIO) {
        let channel = self.channel
        do {
            return try await channel.eventLoop.flatSubmit {
                let opened = channel.eventLoop.makePromise(of: (any Channel).self)
                let wrapped = NIOLoopBoundBox<ChildIO?>(nil, eventLoop: channel.eventLoop)
                do {
                    let ssh = try channel.pipeline.syncOperations.handler(type: NIOSSHHandler.self)
                    ssh.createChannel(opened) { child, _ in
                        child.eventLoop.makeCompletedFuture {
                            let options = child.syncOptions
                            // Sin esto, el EOF del servidor cerraría el canal antes del código de salida
                            try options?.setOption(ChannelOptions.allowRemoteHalfClosure, value: true)
                            try child.pipeline.syncOperations.addHandler(
                                CommandHandler(command: command, result: result))
                            wrapped.value = try ChildIO(
                                wrappingChannelSynchronously: child,
                                configuration: .init(isOutboundHalfClosureEnabled: true))
                        }
                    }
                } catch {
                    opened.fail(error)
                }
                return opened.futureResult.flatMapThrowing { child in
                    guard let io = wrapped.value else { throw SSHError.connectionLost }
                    return (child, io)
                }
            }.get()
        } catch {
            throw error as? SSHError ?? SSHError.connectionLost
        }
    }
}

// MARK: - Negociación y autenticación

/// Completa `ready` cuando el servidor acepta la clave, o con el motivo del fallo.
private final class HandshakeHandler: ChannelInboundHandler {
    typealias InboundIn = Any

    let outcome: EventLoopFuture<Void>
    private var ready: EventLoopPromise<Void>?
    private let limit: TimeAmount
    private var timer: Scheduled<Void>?
    private var context: ChannelHandlerContext?

    init(ready: EventLoopPromise<Void>, limit: TimeAmount) {
        self.outcome = ready.futureResult
        self.ready = ready
        self.limit = limit
    }

    func handlerAdded(context: ChannelHandlerContext) {
        self.context = context
        startTimer()
    }

    func handlerRemoved(context: ChannelHandlerContext) {
        finish(SSHError.connectionLost)
        self.context = nil
    }

    func startTimer() {
        guard ready != nil, let context else { return }
        timer?.cancel()
        timer = context.eventLoop.assumeIsolated().scheduleTask(in: limit) {
            self.finish(SSHError.timedOut)
            self.context?.close(promise: nil)
        }
    }

    func pauseTimer() {
        timer?.cancel()
        timer = nil
    }

    func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
        if event is UserAuthSuccessEvent { finish(nil) }
        context.fireUserInboundEventTriggered(event)
    }

    func errorCaught(context: ChannelHandlerContext, error: any Error) {
        finish(error as? SSHError ?? SSHError.connectionFailed("\(error)"))
        context.close(promise: nil)
    }

    func channelInactive(context: ChannelHandlerContext) {
        finish(SSHError.connectionLost)
        context.fireChannelInactive()
    }

    private func finish(_ error: (any Error)?) {
        pauseTimer()
        guard let ready else { return }
        self.ready = nil
        if let error { ready.fail(error) } else { ready.succeed(()) }
    }
}

/// Ofrece la clave una vez; si el servidor vuelve a preguntar es que la ha rechazado.
private final class SingleKeyAuth: NIOSSHClientUserAuthenticationDelegate {
    private let username: String
    private var key: SSHPrivateKey?

    init(username: String, key: SSHPrivateKey) {
        self.username = username
        self.key = key
    }

    func nextAuthenticationType(
        availableMethods: NIOSSHAvailableUserAuthenticationMethods,
        nextChallengePromise: EventLoopPromise<NIOSSHUserAuthenticationOffer?>
    ) {
        guard let key, availableMethods.contains(.publicKey) else {
            nextChallengePromise.fail(SSHError.authenticationFailed)
            return
        }
        self.key = nil
        nextChallengePromise.succeed(
            .init(username: username, serviceName: "", offer: .privateKey(.init(privateKey: key.nioKey))))
    }
}

private final class HostKeyCheck: NIOSSHClientServerAuthenticationDelegate {
    private let verify: HostKeyVerifier
    private let pause: () -> Void
    private let resume: () -> Void

    init(verify: @escaping HostKeyVerifier, pause: @escaping () -> Void, resume: @escaping () -> Void) {
        self.verify = verify
        self.pause = pause
        self.resume = resume
    }

    func validateHostKey(hostKey: NIOSSHPublicKey, validationCompletePromise: EventLoopPromise<Void>) {
        pause()
        let verify = self.verify
        let answer = validationCompletePromise.futureResult.eventLoop.makePromise(of: Void.self)
        answer.futureResult.assumeIsolated().whenComplete { result in
            self.resume()
            validationCompletePromise.completeWith(result)
        }
        Task {
            if await verify(HostKey(hostKey)) {
                answer.succeed(())
            } else {
                answer.fail(SSHError.hostKeyRejected)
            }
        }
    }
}

// MARK: - Comandos

/// Lo que se sabe del comando al cerrarse su canal.
private final class CommandResult: Sendable {
    private struct State {
        var status: Int?
        var stderr = Data()
        var failure: SSHError?
    }
    private let state = NIOLockedValueBox(State())

    var failure: SSHError? { state.withLockedValue { $0.failure } }

    func exited(_ status: Int) { state.withLockedValue { $0.status = status } }

    func failed(_ error: SSHError) { state.withLockedValue { $0.failure = $0.failure ?? error } }

    func appendError(_ buffer: ByteBuffer) {
        state.withLockedValue {
            let room = max(0, 16_384 - $0.stderr.count)
            $0.stderr.append(contentsOf: buffer.readableBytesView.prefix(room))
        }
    }

    func check() throws {
        let state = state.withLockedValue { $0 }
        if let failure = state.failure { throw failure }
        guard let status = state.status else { throw SSHError.connectionLost }
        guard status == 0 else {
            let message = String(decoding: state.stderr, as: UTF8.self)
            throw SSHError.commandFailed(
                status: status, message: message.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }
}

/// Lanza el comando y separa salida estándar, errores y código de salida.
private final class CommandHandler: ChannelDuplexHandler {
    typealias InboundIn = SSHChannelData
    typealias InboundOut = ByteBuffer
    typealias OutboundIn = SSHChannelData
    typealias OutboundOut = SSHChannelData

    private let command: String
    private let result: CommandResult

    init(command: String, result: CommandResult) {
        self.command = command
        self.result = result
    }

    func channelActive(context: ChannelHandlerContext) {
        context.triggerUserOutboundEvent(
            SSHChannelRequestEvent.ExecRequest(command: command, wantReply: true), promise: nil)
        context.fireChannelActive()
    }

    /// En SSH el cierre no se completa hasta que el servidor lo confirma, y `sshd` no lo hace mientras
    /// el comando siga vivo. Se envía el aviso y no se espera, para que cancelar sea inmediato.
    func close(context: ChannelHandlerContext, mode: CloseMode, promise: EventLoopPromise<Void>?) {
        guard mode == .all else { return context.close(mode: mode, promise: promise) }
        context.close(mode: .all, promise: nil)
        promise?.succeed(())
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let message = unwrapInboundIn(data)
        guard case .byteBuffer(let buffer) = message.data else { return }
        switch message.type {
        case .channel: context.fireChannelRead(wrapInboundOut(buffer))
        case .stdErr: result.appendError(buffer)
        default: break
        }
    }

    func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
        switch event {
        case let event as SSHChannelRequestEvent.ExitStatus:
            result.exited(Int(event.exitStatus))
        case let event as SSHChannelRequestEvent.ExitSignal:
            result.failed(.commandFailed(status: -1, message: localized("Comando interrumpido (%@)", event.signalName)))
        case is ChannelFailureEvent:
            result.failed(.commandRejected)
            context.close(promise: nil)
        default:
            context.fireUserInboundEventTriggered(event)
        }
    }
}
