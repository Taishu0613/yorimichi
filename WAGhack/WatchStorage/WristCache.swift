import Foundation
import Security

/// Watch本体と文字盤が共用する1件だけの表示用データ。iCloudには同期しない。
enum WristCache {
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.wakasugi.yorimichi.wrist",
         kSecAttrAccount as String: "current"]
    }

    static func read() -> WristTown? {
        var search = query
        search[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(search as CFDictionary, &result) == errSecSuccess,
              let bytes = result as? Data else { return nil }
        return try? JSONDecoder().decode(WristTown.self, from: bytes)
    }

    static func write(_ town: WristTown?) {
        guard let town, let bytes = try? JSONEncoder().encode(town) else {
            SecItemDelete(query as CFDictionary)
            return
        }
        let values = [kSecValueData as String: bytes as Any,
                      kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        if SecItemUpdate(query as CFDictionary, values as CFDictionary) == errSecItemNotFound {
            SecItemAdd(query.merging(values) { _, new in new } as CFDictionary, nil)
        }
    }
}
