import Foundation
import Security

enum PinStore {
    private static let service = "dev.ome.Ome.pin"

    static func read(serial: String) -> String? {
        var query = base(serial)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func save(_ pin: String, serial: String) {
        SecItemDelete(base(serial) as CFDictionary)
        var item = base(serial)
        item[kSecValueData as String] = Data(pin.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
    }

    static func forget(serial: String) {
        SecItemDelete(base(serial) as CFDictionary)
    }

    private static func base(_ serial: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: serial]
    }
}
