import Foundation
import WidgetKit

/// 小组件按钮 / 快捷指令共用的执行层。
/// App 进程里跑时直接走 Keychain 里的登录态；Widget 扩展进程里跑时要求
/// entitlements 里配了共享 Keychain（付费账号），否则会抛「需要先在 App 里登录」。
enum CarIntentEngine {

    enum EngineError: LocalizedError {
        case notLoggedIn
        case noCar
        case failed(String)

        var errorDescription: String? {
            switch self {
            case .notLoggedIn: return "还没登录，先打开 App 登录一次"
            case .noCar: return "还没绑定车辆"
            case .failed(let m): return m
            }
        }
    }

    static func loggedIn() -> Bool { (Store.get("token")?.isEmpty == false) }

    /// 执行一条普通指令（UnLockDoor / LockDoor / OpenWindow …）
    @discardableResult
    static func run(_ cmd: String) async throws -> String {
        guard loggedIn() else { throw EngineError.notLoggedIn }
        guard (Store.get("carId")?.isEmpty == false) else { throw EngineError.noCar }
        do {
            let r = try await ChangAnAPI.exec(cmd)
            let out = r.isEmpty ? "已下发" : r
            CarGroup.recordAction("已下发：\(CarCommand.label(cmd))")
            return out
        } catch {
            CarGroup.recordAction("失败：\(CarCommand.label(cmd))")
            throw EngineError.failed(error.localizedDescription)
        }
    }

    /// 空调走开放平台（openAir / closeAir）
    @discardableResult
    static func air(on: Bool, temperature: Int = 0) async throws -> String {
        guard loggedIn() else { throw EngineError.notLoggedIn }
        do {
            let r = try await ChangAnAPI.openExec(on ? "openAir" : "closeAir",
                                                  temperature: on ? temperature : 0)
            CarGroup.recordAction("已下发：\(on ? "开空调" : "关空调")")
            return r.isEmpty ? "已下发" : r
        } catch {
            CarGroup.recordAction("失败：\(on ? "开空调" : "关空调")")
            throw EngineError.failed(error.localizedDescription)
        }
    }

    /// 一键锁车：锁车 + 关窗 + 关天窗（对照官方 OneKeyLock 的 4.5 秒口径，顺序执行）
    @discardableResult
    static func oneKeyLock() async throws -> String {
        var last = ""
        for cmd in ["CloseWindow", "CloseDormer", "LockDoor"] {
            do { last = try await run(cmd) } catch { throw EngineError.failed("\(CarCommand.label(cmd))失败：\(error.localizedDescription)") }
        }
        return last.isEmpty ? "已下发" : last
    }

    /// 拉一次车况并写进 App Group 快照（小组件刷新 / 快捷指令「车况」用）
    @discardableResult
    static func refreshSnapshot() async throws -> CarGroup.Snapshot {
        guard loggedIn() else { throw EngineError.notLoggedIn }
        let raw = try await ChangAnAPI.statusRaw()
        var snap = CarGroup.Snapshot(raw: raw)
        let prev = CarGroup.load()
        snap.carName = CarGroup.carName().isEmpty
            ? (prev?.carName ?? (Store.get("carName") ?? ""))
            : CarGroup.carName()
        // 车系：Keychain > App Group 设置/快照（没有 App Group 时 Keychain 也能跨进程）
        snap.modelKey = CarGroup.modelStyle(snapshot: prev)
        CarGroup.save(snap)
        return snap
    }

    /// 小组件 TimelineProvider 里用：拉完只写快照，不 reload（避免自己触发自己）
    @discardableResult
    static func refreshSnapshotQuiet() async throws -> CarGroup.Snapshot {
        guard loggedIn() else { throw EngineError.notLoggedIn }
        let raw = try await ChangAnAPI.statusRaw()
        var snap = CarGroup.Snapshot(raw: raw)
        let prev = CarGroup.load()
        snap.carName = (prev?.carName.isEmpty == false ? prev!.carName : CarGroup.carName())
        if snap.carName.isEmpty { snap.carName = Store.get("carName") ?? "" }
        snap.modelKey = CarGroup.modelStyle(snapshot: prev)
        CarGroup.saveQuiet(snap)
        return snap
    }

    /// 只执行、不轮询回执的快速版（小组件按钮用，秒回）
    @discardableResult
    static func dispatchFast(_ cmd: String) async throws -> String {
        guard loggedIn() else { throw EngineError.notLoggedIn }
        _ = try await ChangAnAPI.dispatch(cmd)
        return "已下发"
    }

    /// 指令 → 中文名（intent 的 dialog 文本用）
    static func label(_ cmd: String) -> String { CarCommand.label(cmd) }
}
