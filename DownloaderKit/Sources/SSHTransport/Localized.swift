import Foundation

/// Traduce un mensaje con el catálogo de la app (`Localizable.xcstrings`), sustituyendo cada `%@` en orden.
///
/// El paquete no lleva traducciones propias: sin app, como en `sshprobe`, el texto queda en español.
func localized(_ key: String, _ arguments: String...) -> String {
    var parts = NSLocalizedString(key, bundle: .main, comment: "").components(separatedBy: "%@")[...]
    var text = parts.popFirst() ?? ""
    for (index, part) in parts.enumerated() {
        text += (index < arguments.count ? arguments[index] : "") + part
    }
    return text
}
