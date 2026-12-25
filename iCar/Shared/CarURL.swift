import Foundation

/// carremote:// 深链：小组件按钮在没有 App Group（免费签名）时用链接打开 App，
/// 由 App 进程去执行指令（App 进程里有 Keychain 登录态）。
enum CarURL {
    static let scheme = "carremote"

    static func openURL(_ cmd: String, temperature: Int = 0) -> URL? {
        var c = URLComponents()
        c.scheme = scheme
        c.host = "cmd"
        var items = [URLQueryItem(name: "c", value: cmd)]
        if temperature > 0 { items.append(URLQueryItem(name: "t", value: String(temperature))) }
        c.queryItems = items
        return c.url
    }

    static func openApp() -> URL? {
        var c = URLComponents(); c.scheme = scheme; c.host = "open"
        return c.url
    }
}
