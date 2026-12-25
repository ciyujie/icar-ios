import Foundation

/// 只在 App target 里编译（要访问 NativeBridge）。
extension CarURL {
    @MainActor
    static func handle(_ url: URL) async {
        guard url.scheme == scheme else { return }
        if url.host == "open" { return }
        guard url.host == "cmd" else { return }
        let comp = URLComponents(url: url, resolvingAgainstBaseURL: false)
        guard let item = comp?.queryItems?.first(where: { $0.name == "c" }),
              let cmd = item.value, !cmd.isEmpty else { return }
        let name = CarCommand.label(cmd)
        do {
            if cmd == "openAir" || cmd == "closeAir" {
                let t = Int(comp?.queryItems?.first(where: { $0.name == "t" })?.value ?? "") ?? 24
                _ = try await CarIntentEngine.air(on: cmd == "openAir", temperature: t)
            } else {
                _ = try await CarIntentEngine.run(cmd)
            }
            toastJS("\(name)已下发")
        } catch {
            toastJS("\(name)失败：\(error.localizedDescription)")
        }
    }

    @MainActor
    private static func toastJS(_ msg: String) {
        let esc = msg.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: " ")
        let js = "if(window.toast)toast(\"\(esc)\",\"ok\");"
        NativeBridge.shared.webView?.evaluateJavaScript(js, completionHandler: nil)
    }
}
