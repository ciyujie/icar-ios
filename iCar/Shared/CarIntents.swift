import AppIntents
import AudioToolbox
import Foundation
import WidgetKit

/// 小组件按钮 / 确认 / 取消的震动提示（扩展进程里只能用系统震动 API）
@inline(__always) private func widgetVibrate() {
    AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
}

// MARK: - 指令枚举（快捷指令里可选，Shortcuts 会列出来）

enum CarCommandOption: String, AppEnum, CaseIterable {
    case unlock = "UnLockDoor"
    case lock = "LockDoor"
    case openWindow = "OpenWindow"
    case closeWindow = "CloseWindow"
    case windowSlit = "WindowSlit"
    case sunroofTilt = "SkyWindowLiftUp"
    case sunroofOpen = "OpenDormer"
    case sunroofClose = "CloseDormer"
    case findCar = "RemoteSearchCar"
    case engineOn = "OpenEngine"
    case engineOff = "CloseEngine"
    case flashLight = "FlashLight"
    case acOn = "openAir"
    case acOff = "closeAir"

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "车辆指令"
    static var caseDisplayRepresentations: [CarCommandOption: DisplayRepresentation] = [
        .unlock: "解锁", .lock: "锁车", .openWindow: "开窗", .closeWindow: "关窗",
        .windowSlit: "留缝", .sunroofTilt: "天窗翘起", .sunroofOpen: "天窗全开",
        .sunroofClose: "关天窗", .findCar: "寻车", .engineOn: "启动", .engineOff: "熄火",
        .flashLight: "闪灯", .acOn: "开空调", .acOff: "关空调",
    ]
}

// MARK: - 通用执行

private func runCommand(_ cmd: String, temperature: Int = 0) async throws -> String {
    if cmd == "openAir" || cmd == "closeAir" {
        return try await CarIntentEngine.air(on: cmd == "openAir", temperature: temperature)
    }
    return try await CarIntentEngine.run(cmd)
}

// MARK: - 快捷指令（Shortcuts）可用的一批

/// 一条通用指令：在快捷指令里选「控制车辆」，再选指令
struct ControlCarIntent: AppIntent {
    static var title: LocalizedStringResource = "控制车辆"
    static var description = IntentDescription("下发一条控车指令（解锁、锁车、开关窗、空调等）")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "指令")
    var command: CarCommandOption

    @Parameter(title: "空调温度", description: "只有开空调时生效，18–32℃", default: 24)
    var temperature: Int

    init() {}
    init(command: CarCommandOption, temperature: Int = 24) {
        self.command = command
        self.temperature = temperature
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let r = try await runCommand(command.rawValue, temperature: temperature)
        return .result(dialog: "\(CarCommand.label(command.rawValue))：\(r)")
    }
}

struct LockCarIntent: AppIntent {
    static var title: LocalizedStringResource = "锁车"
    static var description = IntentDescription("远程锁车")
    static var openAppWhenRun: Bool = false
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "锁车：\(try await runCommand("LockDoor"))")
    }
}

struct UnlockCarIntent: AppIntent {
    static var title: LocalizedStringResource = "解锁"
    static var description = IntentDescription("远程解锁车门")
    static var openAppWhenRun: Bool = false
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "解锁：\(try await runCommand("UnLockDoor"))")
    }
}

/// 一键锁车：关窗 → 关天窗 → 锁车（对照官方 OneKeyLock 的顺序）
struct OneKeyLockIntent: AppIntent {
    static var title: LocalizedStringResource = "一键锁车"
    static var description = IntentDescription("依次关窗、关天窗、锁车")
    static var openAppWhenRun: Bool = false
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "一键锁车：\(try await CarIntentEngine.oneKeyLock())")
    }
}

struct OpenACIntent: AppIntent {
    static var title: LocalizedStringResource = "开空调"
    static var description = IntentDescription("远程启动空调，可指定温度")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "温度", description: "18–32℃，默认 24", default: 24)
    var temperature: Int

    init() {}
    init(temperature: Int) { self.temperature = temperature }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let t = max(18, min(32, temperature))
        return .result(dialog: "开空调 \(t)℃：\(try await runCommand("openAir", temperature: t))")
    }
}

struct CloseACIntent: AppIntent {
    static var title: LocalizedStringResource = "关空调"
    static var description = IntentDescription("远程关闭空调")
    static var openAppWhenRun: Bool = false
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "关空调：\(try await runCommand("closeAir"))")
    }
}

struct FindCarIntent: AppIntent {
    static var title: LocalizedStringResource = "寻车"
    static var description = IntentDescription("让车闪灯鸣笛，帮你找车")
    static var openAppWhenRun: Bool = false
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "寻车：\(try await runCommand("RemoteSearchCar"))")
    }
}

struct FlashLightsIntent: AppIntent {
    static var title: LocalizedStringResource = "闪灯"
    static var description = IntentDescription("远程闪一下大灯")
    static var openAppWhenRun: Bool = false
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "闪灯：\(try await runCommand("FlashLight"))")
    }
}

struct RefreshStatusIntent: AppIntent {
    static var title: LocalizedStringResource = "刷新车况"
    static var description = IntentDescription("拉一次最新车况，顺便刷新桌面小组件")
    static var openAppWhenRun: Bool = false
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let s = try await CarIntentEngine.refreshSnapshot()
        return .result(dialog: "\(s.locked ? "已锁车" : "未锁车") · 油量 \(s.fuelPct)% · 续航 \(s.range)km")
    }
}

/// 给快捷指令「获取车况」用：返回一段文字，可接朗读/通知
struct CarStatusIntent: AppIntent {
    static var title: LocalizedStringResource = "获取车况"
    static var description = IntentDescription("返回车况摘要文字（锁车、油量、续航、空调）")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let s = try await CarIntentEngine.refreshSnapshot()
        let txt = "\(s.carName.isEmpty ? "车辆" : s.carName)：\(s.locked ? "已锁车" : "未锁车")，油量 \(s.fuelPct)%，续航 \(s.range) 公里，空调\(s.acOn ? "开启" : "关闭")，数据时间 \(s.time)"
        return .result(value: txt, dialog: "\(txt)")
    }
}

// MARK: - 小组件按钮（二次确认：先记待确认指令，组件里出现 确认/取消）

/// 小组件底部的指令按钮走这个：App 里开着「操作二次确认」时先不执行，只在 App Group 记下待确认指令
/// 并刷新组件（组件显示确认条），等用户点「确认」再下发；关掉二次确认就直接执行。
struct WidgetCommandIntent: AppIntent {
    static var title: LocalizedStringResource = "小组件控车"
    static var description = IntentDescription("小组件上的控车按钮；开启二次确认时会先在小组件里确认")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "指令")
    var command: CarCommandOption

    init() {}
    init(command: CarCommandOption) { self.command = command }

    func perform() async throws -> some IntentResult {
        widgetVibrate()
        if CarGroup.confirmEnabled() {
            CarGroup.setPendingConfirm(command.rawValue)
            WidgetCenter.shared.reloadAllTimelines()
            return .result()
        }
        _ = try await runCommand(command.rawValue, temperature: 24)
        return .result()
    }
}

/// 小组件确认条上的「确认」：取出待确认指令并真正执行
struct WidgetConfirmIntent: AppIntent {
    static var title: LocalizedStringResource = "确认小组件指令"
    static var openAppWhenRun: Bool = false

    init() {}

    func perform() async throws -> some IntentResult {
        widgetVibrate()
        if let cmd = CarGroup.takePendingConfirm() {
            _ = try await runCommand(cmd, temperature: 24)
        }
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

/// 小组件确认条上的「取消」：清掉待确认指令
struct WidgetCancelIntent: AppIntent {
    static var title: LocalizedStringResource = "取消小组件指令"
    static var openAppWhenRun: Bool = false

    init() {}

    func perform() async throws -> some IntentResult {
        widgetVibrate()
        if let cmd = CarGroup.pendingConfirm() {
            CarGroup.recordAction("已取消：\(CarCommand.label(cmd))")
        }
        CarGroup.clearPendingConfirm()
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

// MARK: - 快捷指令 App 里显示的入口分组

struct CarShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: LockCarIntent(),
                    phrases: ["用 \(.applicationName) 锁车"],
                    shortTitle: "锁车", systemImageName: "lock.fill")
        AppShortcut(intent: UnlockCarIntent(),
                    phrases: ["用 \(.applicationName) 解锁"],
                    shortTitle: "解锁", systemImageName: "lock.open.fill")
        AppShortcut(intent: OpenACIntent(),
                    phrases: ["用 \(.applicationName) 开空调"],
                    shortTitle: "开空调", systemImageName: "snowflake")
        AppShortcut(intent: FindCarIntent(),
                    phrases: ["用 \(.applicationName) 寻车"],
                    shortTitle: "寻车", systemImageName: "location.fill")
        AppShortcut(intent: RefreshStatusIntent(),
                    phrases: ["用 \(.applicationName) 刷新车况"],
                    shortTitle: "刷新车况", systemImageName: "arrow.clockwise")
    }
}
