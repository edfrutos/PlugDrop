import Foundation
import Security

/// Contraseñas de las claves SSH en el llavero, identificadas por la huella de la clave.
enum Keychain {
    private static func query(_ fingerprint: String) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: "com.edefrutos.plugdrop.clave-ssh",
            kSecAttrAccount: fingerprint,
        ]
    }

    static func passphrase(for fingerprint: String) -> String? {
        var item: CFTypeRef?
        let search = query(fingerprint).merging([kSecReturnData: true]) { $1 }
        guard SecItemCopyMatching(search as CFDictionary, &item) == errSecSuccess, let data = item as? Data
        else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func save(_ passphrase: String, for fingerprint: String) throws {
        delete(fingerprint)
        let item = query(fingerprint).merging([
            kSecValueData: Data(passphrase.utf8),
            kSecAttrLabel: String(localized: "PlugDrop: clave SSH"),
        ]) { $1 }
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }

    static func delete(_ fingerprint: String) {
        SecItemDelete(query(fingerprint) as CFDictionary)
    }
}
