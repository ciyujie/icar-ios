import Foundation
import Security

/// 登录态放 Keychain，比 UserDefaults 安全。
///
/// 小组件扩展进程读不到 App 的 Keychain（除非付费账号配共享 Keychain 组），
/// 所以这里在 App Group 可用的前提下，把小组件要用到的那几个键（token / carId / pinCode …）
/// 同时镜像一份到 App Group，小组件那边的 Store.get 先从 Keychain 拿，拿不到再读镜像。
/// 官方 长安控车 1.11.8 的 CarCore 是 `carremote.credentials` 共享 + 共享 Keychain 组，
/// 我们这条是在免费签名也能跑通普通 App、付费签名下小组件也能读登录态的做法。
enum Store {
    private static let service = "cn.icar.native"
    private static let mirrorPrefix = "store."

    private static func q(_ key: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
    }

    static func set(_ value: String, for key: String) {
        guard let data = value.data(using: .utf8) else { return }
        let base = q(key)
        SecItemDelete(base as CFDictionary)
        var add = base
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        let st = SecItemAdd(add as CFDictionary, nil)
        // App Group 可用（付费账号）时镜像一份给小组件；不可用就跳过
        if st == errSecSuccess, let d = CarGroup.defaults {
            d.set(value, forKey: mirrorPrefix + key)
        }
    }

    static func get(_ key: String) -> String? {
        var out: AnyObject?
        var query = q(key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        if SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess,
           let data = out as? Data, let s = String(data: data, encoding: .utf8), !s.isEmpty {
            return s
        }
        // Widget 进程：Keychain 拿不到就读 App Group 镜像
        if let s = CarGroup.defaults?.string(forKey: mirrorPrefix + key), !s.isEmpty {
            return s
        }
        return nil
    }

    static func del(_ key: String) {
        SecItemDelete(q(key) as CFDictionary)
        CarGroup.defaults?.removeObject(forKey: mirrorPrefix + key)
    }
}
