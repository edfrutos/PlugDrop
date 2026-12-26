import Foundation

public enum SSHError: Error, Equatable, Sendable {
    // Clave privada
    case invalidPrivateKey
    case encryptedPrivateKey
    case wrongPassphrase
    case unsupportedKeyCipher(String)
    case unsupportedKeyType(String)
    // Conexión
    case connectionFailed(String)
    case timedOut
    case hostKeyRejected
    case authenticationFailed
    case connectionLost
    // Comandos
    case commandRejected
    case commandFailed(status: Int, message: String)
    case outputTooLarge
}

extension SSHError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .invalidPrivateKey:
            localized("El archivo no es una clave privada OpenSSH válida.")
        case .encryptedPrivateKey:
            localized("La clave está protegida con contraseña.")
        case .wrongPassphrase:
            localized("La contraseña de la clave no es correcta.")
        case .unsupportedKeyCipher(let cipher):
            localized("La clave está protegida con un cifrado no admitido: %@. Cambia su contraseña con «ssh-keygen -p -Z aes256-ctr -f» seguido de la ruta de la clave.", cipher)
        case .unsupportedKeyType(let type):
            localized("Tipo de clave no admitido: %@. Usa una clave Ed25519 o ECDSA.", type)
        case .connectionFailed(let reason):
            localized("No se pudo conectar con el servidor: %@", reason)
        case .timedOut:
            localized("El servidor no respondió a tiempo.")
        case .hostKeyRejected:
            localized("La identidad del servidor no es de confianza.")
        case .authenticationFailed:
            localized("El servidor rechazó el usuario o la clave.")
        case .connectionLost:
            localized("Se perdió la conexión con el servidor.")
        case .commandRejected:
            localized("El servidor no permite ejecutar comandos.")
        case .commandFailed(let status, let message):
            message.isEmpty ? localized("El comando falló con código %@.", String(status)) : message
        case .outputTooLarge:
            localized("La respuesta del servidor es demasiado grande.")
        }
    }
}
