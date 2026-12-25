import SwiftUI

@main
struct iCarApp: App {
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // 照片缩略图 / 3D 资源走本地服务，但不是每次都值得重下；给个更大的缓存
        URLCache.shared = URLCache(memoryCapacity: 32 << 20,
                                   diskCapacity: 256 << 20,
                                   diskPath: "icar-cache")
        Hardening.start()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .onOpenURL { url in
                    Task { @MainActor in await CarURL.handle(url) }
                }
                .onChange(of: scenePhase) { phase in
                    // 回到前台顺手刷一次车况并更新小组件快照（没登录会自动跳过）
                    if phase == .active {
                        Task { @MainActor in
                            NativeBridge.shared.syncWidgetAppearanceFromStore()
                        }
                        Task { _ = try? await CarIntentEngine.refreshSnapshot() }
                    }
                }
        }
    }
}
