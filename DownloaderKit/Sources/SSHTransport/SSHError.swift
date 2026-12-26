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
            "El archivo no es una clave privada OpenSSH válida."
        case .encryptedPrivateKey:
            "La clave está protegida con contraseña."
        case .wrongPassphrase:
            "La contraseña de la clave no es correcta."
        case .unsupportedKeyCipher(let cipher):
            "La clave está protegida con un cifrado no admitido: \(cipher). Cambia su contraseña con «ssh-keygen -p -Z aes256-ctr -f» seguido de la ruta de la clave."
        case .unsupportedKeyType(let type):
            "Tipo de clave no admitido: \(type). Usa una clave Ed25519 o ECDSA."
        case .connectionFailed(let reason):
            "No se pudo conectar con el servidor: \(reason)"
        case .timedOut:
            "El servidor no respondió a tiempo."
        case .hostKeyRejected:
            "La identidad del servidor no es de confianza."
        case .authenticationFailed:
            "El servidor rechazó el usuario o la clave."
        case .connectionLost:
            "Se perdió la conexión con el servidor."
        case .commandRejected:
            "El servidor no permite ejecutar comandos."
        case .commandFailed(let status, let message):
            message.isEmpty ? "El comando falló con código \(status)." : message
        case .outputTooLarge:
            "La respuesta del servidor es demasiado grande."
        }
    }
}
