import Foundation
import WidgetKit

/// 岁岁长安 App 与小组件之间的共享数据（App Group）。
/// 小组件不用自己登录也能显示车况：App 写车况快照 + 设置，小组件读共享数据渲染。
/// App Group 属于付费开发者账号能力；免费签名时 group 不可用，小组件会显示占位。
/// 共享字段统一用 `suisui.` 前缀（岁岁长安的命名空间）。
enum CarGroup {
    static let id = "group.cn.icar.native"
    static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id)
    }
    static var available: Bool { containerURL != nil }
    static var defaults: UserDefaults? {
        guard available else { return nil }
        return UserDefaults(suiteName: id)
    }

    // 跨进程共享的次级存储（岁岁长安自己的 .bin 文件）：快照/设置同时写 UserDefaults 和
    // App Group 容器里的 .bin 文件，小组件读文件优先。组件进程里的 UserDefaults 可能缓存旧值，
    // 文件是跨进程最稳的通道，所有小组件状态都按「文件优先 + UserDefaults 兜底」处理。
    private static func sharedFile(_ name: String) -> URL? {
        containerURL?.appendingPathComponent(name)
    }

    private static func writeSharedFile(_ name: String, _ data: Data) {
        guard let u = sharedFile(name) else { return }
        try? data.write(to: u, options: .atomic)
    }

    private static func readSharedFile(_ name: String) -> Data? {
        guard let u = sharedFile(name), let d = try? Data(contentsOf: u), !d.isEmpty else { return nil }
        return d
    }

    private static func removeSharedFile(_ name: String) {
        if let u = sharedFile(name) { try? FileManager.default.removeItem(at: u) }
    }

    /// 岁岁长安小组件设置：当前车系样式（自动跟 App）+ 二次确认开关
    struct Settings: Codable {
        /// 当前车系 key（c211…），App 换车系/车模时写入；小组件按它取侧图（空=还没写过）
        var carModelStyle: String = ""
        /// 小组件按钮二次确认（默认开）
        var widgetConfirm: Bool = true
        /// 车漆 key（white/silver/grey/black/red/blue；nil=还没写过）
        var carPaint: String? = nil
        /// 小组件背景：gray / color / white（nil=还没写过）
        var backdrop: String? = nil

        init() {}
        init(carModelStyle: String = "", widgetConfirm: Bool = true, carPaint: String? = nil,
             backdrop: String? = nil) {
            self.carModelStyle = carModelStyle
            self.widgetConfirm = widgetConfirm
            self.carPaint = carPaint
            self.backdrop = backdrop
        }
    }

    /// 设置读取：App Group 文件优先，UserDefaults 兜底（避免组件进程读到缓存旧值）
    static func loadSettings() -> Settings {
        if let d = readSharedFile(settingsFileName),
           let s = try? JSONDecoder().decode(Settings.self, from: d) { return s }
        let ud = defaults
        _ = ud?.synchronize()
        if let d = ud?.data(forKey: settingsKey),
           let s = try? JSONDecoder().decode(Settings.self, from: d) { return s }
        return Settings()
    }

    /// 设置写入：文件 + UserDefaults 双写，再通知小组件刷新
    @discardableResult
    static func saveSettings(_ s: Settings, reload: Bool = true) -> Bool {
        guard let ud = defaults, let data = try? JSONEncoder().encode(s) else { return false }
        writeSharedFile(settingsFileName, data)
        ud.set(data, forKey: settingsKey)
        _ = ud.synchronize()
        if reload { requestReload() }
        return true
    }

    private static let carModelFileName = "suisui.carModel"

    /// 小组件车模：直接用 App 同步过来的当前车系
    /// 读的顺序：Keychain（签名没有 App Group 时唯一能跨进程的通道，token 也靠它）→
    /// 纯文本 suisui.carModel → 共享设置 carModelStyle → 快照 modelKey → c211
    static func modelStyle(snapshot: Snapshot?) -> String {
        if let k = Store.get("widgetCarModel"), modelKeys.contains(k) { return k }
        if let d = readSharedFile(carModelFileName),
           let t = String(data: d, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           modelKeys.contains(t) { return t }
        let s = loadSettings()
        if modelKeys.contains(s.carModelStyle) { return s.carModelStyle }
        if let k = snapshot?.modelKey, modelKeys.contains(k) { return k }
        return "c211"
    }

    /// App 换车系/车模时把当前车系 key 写进 Keychain + 纯文本文件 + 共享设置；变了才刷新
    @discardableResult
    static func setCarModelStyle(_ style: String) -> Bool {
        guard modelKeys.contains(style) else { return false }
        let kcOld = Store.get("widgetCarModel") ?? ""
        if kcOld != style { Store.set(style, for: "widgetCarModel") }
        if let d = style.data(using: .utf8) { writeSharedFile(carModelFileName, d) }
        var s = loadSettings()
        var changed = kcOld != style
        if s.carModelStyle != style {
            s.carModelStyle = style
            if saveSettings(s) { changed = true }
        }
        return changed
    }

    // MARK: 车漆（和车模一样：Keychain 优先，其次共享设置，再 white）

    static let paintKeys = ["white", "silver", "grey", "black", "red", "blue"]

    static func resolvePaint(_ saved: String) -> String {
        let v = saved.trimmingCharacters(in: .whitespaces).lowercased()
        return paintKeys.contains(v) ? v : "white"
    }

    /// 小组件车漆：Keychain widgetCarPaint（没有 App Group 时也能跨进程）→ 共享设置 carPaint → white
    static func carPaint() -> String {
        if let k = Store.get("widgetCarPaint"), paintKeys.contains(k) { return k }
        if let k = loadSettings().carPaint, paintKeys.contains(k) { return k }
        return "white"
    }

    /// App 换车漆时写入 Keychain + 共享设置；变了才刷新
    @discardableResult
    static func setCarPaint(_ paint: String) -> Bool {
        let p = resolvePaint(paint)
        let kcOld = Store.get("widgetCarPaint") ?? ""
        if kcOld != p { Store.set(p, for: "widgetCarPaint") }
        var s = loadSettings()
        var changed = kcOld != p
        if s.carPaint != p {
            s.carPaint = p
            if saveSettings(s) { changed = true }
        }
        return changed
    }

    // MARK: 小组件背景（灰色/彩色/白色；Keychain 优先，没有 App Group 也能跨进程）

    static let backdropKeys = ["gray", "color", "white"]

    static func resolveBackdrop(_ saved: String) -> String {
        let v = saved.trimmingCharacters(in: .whitespaces).lowercased()
        return backdropKeys.contains(v) ? v : "gray"
    }

    static func backdropStyle() -> String {
        if let v = Store.get("widgetBackdrop"), backdropKeys.contains(v) { return v }
        if let v = loadSettings().backdrop, backdropKeys.contains(v) { return v }
        return "gray"
    }

    @discardableResult
    static func setBackdrop(_ style: String) -> Bool {
        let v = resolveBackdrop(style)
        let kcOld = Store.get("widgetBackdrop") ?? ""
        if kcOld != v { Store.set(v, for: "widgetBackdrop") }
        var s = loadSettings()
        var changed = kcOld != v
        if s.backdrop != v {
            s.backdrop = v
            if saveSettings(s) { changed = true }
        }
        return changed
    }

    private static let snapshotKey = "suisui.statusSnapshot"
    private static let settingsKey = "suisui.settings"
    private static let settingsFileName = "suisui.settings.bin"
    private static let commandsKey = "icar.widgetCommands"
    private static let nameKey = "icar.widgetCarName"

    /// 小组件要显示的一份车况快照（字段照着网页 statusJson 挑，够小组件用就行）
    struct Snapshot: Codable {
        var carName: String = ""
        var locked: Bool = false
        var online: Bool = false
        var time: String = "--"
        var fuelPct: Int = 0
        var liter: Double = 0
        var range: Int = 0
        var odo: Int = 0
        var acOn: Bool = false
        var acTemp: String = "26"
        var tempIn: Int = 0
        var tempOut: Int = 0
        var updated: Double = 0
        // 小组件车模用：App 当前车系 key
        var modelKey: String? = "c211"

        /// 从服务端原始车况（/app2/api/car/data 的 data）组装，口径与网页一致
        init() {}

        init(raw d: [String: Any]) {
            func num(_ k: String) -> Double {
                if let n = d[k] as? NSNumber { return n.doubleValue }
                if let s = d[k] as? String, let v = Double(s) { return v }
                return 0
            }
            func int(_ k: String) -> Int { Int(num(k)) }
            let liter = num("fuelLeftover")
            let reported = int("remainingFuel")
            let fuelLocal: Int = liter > 0 ? max(0, min(100, Int((liter / 50 * 100).rounded()))) : max(0, min(100, reported))
            fuelPct = fuelLocal
            self.liter = liter
            range = int("remainedOilMile")
            odo = Int(num("totalOdometer"))
            tempIn = int("vehicleTemperature")
            tempOut = int("environmentalTemp")
            locked = int("driverDoorLock") == 0 && int("passengerDoorLock") == 0
                && int("leftRearDoorLock") == 0 && int("rightRearDoorLock") == 0
            if let air = d["air"] as? [String: Any] {
                func airNum(_ keys: String...) -> Double {
                    for k in keys {
                        if let n = air[k] as? NSNumber { return n.doubleValue }
                        if let s = air[k] as? String, let v = Double(s) { return v }
                    }
                    return 0
                }
                let wind = airNum("wind", "windLevel", "fanSpeed")
                if let st = air["status"] as? NSNumber { acOn = st.intValue == 1 }
                else if let st = air["status"] as? String { acOn = st == "1" }
                else { acOn = wind > 0 && wind <= 20 }
                acTemp = (air["temperature"] as? String) ?? "26"
            }
            let tt = (d["terminalTime"] as? String) ?? ""
            time = tt.count >= 16 ? String(tt.dropFirst(11).prefix(5)) : "--"
            updated = Date().timeIntervalSince1970
        }

        /// 从网页用的 statusJson（NativeBridge.statusPayload 的输出）组装
        init(payload p: [String: Any]) {
            func num(_ k: String) -> Double {
                if let n = p[k] as? NSNumber { return n.doubleValue }
                if let s = p[k] as? String, let v = Double(s) { return v }
                return 0
            }
            fuelPct = Int(num("fuelLocal"))
            range = Int(num("range"))
            odo = Int(num("odo"))
            tempIn = Int(num("tempIn"))
            tempOut = Int(num("tempOut"))
            locked = (p["locked"] as? Bool) ?? false
            online = (p["online"] as? Bool) ?? false
            acOn = (p["acOn"] as? Bool) ?? false
            acTemp = (p["acTemp"] as? String) ?? "26"
            time = (p["time"] as? String) ?? "--"
            updated = Date().timeIntervalSince1970
        }
    }

    private static func requestReload() {
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// 车况快照只在「显示内容真的变了」时才请求刷新（网页亮屏每 45 秒拉一次车况，
    /// 每次都 reload 太频繁；只更新 updated 时间戳不算变化）
    static func save(_ s: Snapshot) {
        let prev = load()
        saveQuiet(s)
        guard let prev = prev else { requestReload(); return }
        let changed = prev.carName != s.carName || prev.locked != s.locked || prev.online != s.online
            || prev.time != s.time || prev.fuelPct != s.fuelPct || prev.liter != s.liter
            || prev.range != s.range || prev.odo != s.odo || prev.acOn != s.acOn
            || prev.acTemp != s.acTemp || prev.tempIn != s.tempIn || prev.tempOut != s.tempOut
            || prev.modelKey != s.modelKey
        if changed { requestReload() }
    }

    /// 只写不刷新时间线（小组件自己的 TimelineProvider 里拉完车况用，避免 reload 循环）
    private static let snapshotFileName = "suisui.statusSnapshot.bin"

    static func saveQuiet(_ s: Snapshot) {
        guard let d = defaults else { return }
        if let data = try? JSONEncoder().encode(s) {
            writeSharedFile(snapshotFileName, data)   // 小组件优先读文件
            d.set(data, forKey: snapshotKey)
            _ = d.synchronize()   // 写盘后再 reload，别让组件进程读到旧值
        }
    }

    // MARK: 小组件壁纸背景（用户截的空白桌面图裁切块，App Group 文件）

    private static let widgetBgName = "widget-bg.jpg"

    static var widgetBackgroundURL: URL? {
        containerURL?.appendingPathComponent(widgetBgName)
    }

    static func widgetBackgroundData() -> Data? {
        guard let u = widgetBackgroundURL, let d = try? Data(contentsOf: u), !d.isEmpty else { return nil }
        return d
    }

    @discardableResult
    static func saveWidgetBackground(_ data: Data) -> Bool {
        guard let u = widgetBackgroundURL else { return false }
        do {
            try data.write(to: u, options: .atomic)
            requestReload()
            return true
        } catch { return false }
    }

    static func clearWidgetBackground() {
        if let u = widgetBackgroundURL { try? FileManager.default.removeItem(at: u) }
        requestReload()
    }

    // MARK: 二次确认（小组件按钮：先记待确认指令，组件里出现 确认/取消）

    private static let pendingCmdKey = "suisui.widgetPendingCmd"
    private static let pendingAtKey = "suisui.widgetPendingAt"

    /// App 里的「操作二次确认」开关（默认开），写进共享设置给小组件用
    static func setConfirmEnabled(_ on: Bool) {
        Store.set(on ? "1" : "0", for: "widgetConfirm")
        var s = loadSettings()
        if s.widgetConfirm != on {
            s.widgetConfirm = on
            saveSettings(s, reload: false)
        }
    }

    static func confirmEnabled() -> Bool {
        if let v = Store.get("widgetConfirm"), !v.isEmpty { return v != "0" }
        return loadSettings().widgetConfirm
    }

    private struct PendingState: Codable { var cmd: String; var at: Double }
    private static let pendingFileName = "suisui.widgetPending.bin"

    static func setPendingConfirm(_ cmd: String) {
        let at = Date().timeIntervalSince1970
        Store.set(cmd, for: "widgetPendingCmd")
        Store.set(String(at), for: "widgetPendingAt")
        guard let d = defaults else { return }
        if let data = try? JSONEncoder().encode(PendingState(cmd: cmd, at: at)) {
            writeSharedFile(pendingFileName, data)
        }
        d.set(cmd, forKey: pendingCmdKey)
        d.set(at, forKey: pendingAtKey)
        _ = d.synchronize()
    }

    static func pendingConfirm(within sec: TimeInterval = 90) -> String? {
        if let cmd = Store.get("widgetPendingCmd"), !cmd.isEmpty,
           let ats = Store.get("widgetPendingAt"), let at = Double(ats) {
            return Date().timeIntervalSince1970 - at <= sec ? cmd : nil
        }
        if let data = readSharedFile(pendingFileName),
           let st = try? JSONDecoder().decode(PendingState.self, from: data), !st.cmd.isEmpty {
            return Date().timeIntervalSince1970 - st.at <= sec ? st.cmd : nil
        }
        let d = defaults
        _ = d?.synchronize()
        guard let d = d, let cmd = d.string(forKey: pendingCmdKey), !cmd.isEmpty else { return nil }
        let at = (d.object(forKey: pendingAtKey) as? Double) ?? 0
        return Date().timeIntervalSince1970 - at <= sec ? cmd : nil
    }

    /// 取出并清掉待确认指令（超过 90 秒算过期）
    static func takePendingConfirm() -> String? {
        var cmd = ""
        var at = 0.0
        if let kc = Store.get("widgetPendingCmd"), !kc.isEmpty {
            cmd = kc
            if let ats = Store.get("widgetPendingAt"), let v = Double(ats) { at = v }
        }
        Store.del("widgetPendingCmd")
        Store.del("widgetPendingAt")
        if let data = readSharedFile(pendingFileName),
           let st = try? JSONDecoder().decode(PendingState.self, from: data) {
            if cmd.isEmpty { cmd = st.cmd; at = st.at }
        }
        removeSharedFile(pendingFileName)
        if let d = defaults {
            _ = d.synchronize()
            if cmd.isEmpty {
                cmd = d.string(forKey: pendingCmdKey) ?? ""
                at = (d.object(forKey: pendingAtKey) as? Double) ?? 0
            }
            d.removeObject(forKey: pendingCmdKey)
            d.removeObject(forKey: pendingAtKey)
            _ = d.synchronize()
        }
        guard !cmd.isEmpty, Date().timeIntervalSince1970 - at <= 90 else { return nil }
        return cmd
    }

    static func clearPendingConfirm() {
        Store.del("widgetPendingCmd")
        Store.del("widgetPendingAt")
        removeSharedFile(pendingFileName)
        guard let d = defaults else { return }
        d.removeObject(forKey: pendingCmdKey)
        d.removeObject(forKey: pendingAtKey)
        _ = d.synchronize()
    }

    // MARK: 操作反馈（小组件里显示「已下发 解锁」之类）
    private static let lastActionAtKey = "suisui.lastActionAt"
    private static let lastActionTextKey = "suisui.lastActionText"

    private struct ActionState: Codable { var text: String; var at: Double }
    private static let actionFileName = "suisui.lastAction.bin"

    static func recordAction(_ text: String) {
        let at = Date().timeIntervalSince1970
        Store.set(text, for: "widgetLastActionText")
        Store.set(String(at), for: "widgetLastActionAt")
        guard let d = defaults else { WidgetCenter.shared.reloadAllTimelines(); return }
        if let data = try? JSONEncoder().encode(ActionState(text: text, at: at)) {
            writeSharedFile(actionFileName, data)
        }
        d.set(text, forKey: lastActionTextKey)
        d.set(at, forKey: lastActionAtKey)
        _ = d.synchronize()
        WidgetCenter.shared.reloadAllTimelines()
    }

    static func lastAction(within sec: TimeInterval = 45) -> String? {
        if let t = Store.get("widgetLastActionText"), !t.isEmpty,
           let ats = Store.get("widgetLastActionAt"), let at = Double(ats) {
            return Date().timeIntervalSince1970 - at <= sec ? t : nil
        }
        if let data = readSharedFile(actionFileName),
           let st = try? JSONDecoder().decode(ActionState.self, from: data) {
            guard !st.text.isEmpty, Date().timeIntervalSince1970 - st.at <= sec else { return nil }
            return st.text
        }
        guard let d = defaults,
              let at = d.object(forKey: lastActionAtKey) as? Double,
              Date().timeIntervalSince1970 - at <= sec else { return nil }
        let t = d.string(forKey: lastActionTextKey) ?? ""
        return t.isEmpty ? nil : t
    }

    static func load() -> Snapshot? {
        if let data = readSharedFile(snapshotFileName),
           let s = try? JSONDecoder().decode(Snapshot.self, from: data) { return s }
        guard let d = defaults else { return nil }
        _ = d.synchronize()
        guard let data = d.data(forKey: snapshotKey) else { return nil }
        return try? JSONDecoder().decode(Snapshot.self, from: data)
    }

    // MARK: 自定义按钮（网页「更多 → 小组件按钮」里选）

    /// 小组件底部四个按钮：解锁 / 锁车 / 空调 / 启动
    static var defaultCommands: [String] { ["UnLockDoor", "LockDoor", "openAir", "OpenEngine"] }

    // MARK: 车型 key（漏了模型 key 就按 seriesCode 识别，和网页 detectModelKey 一致）

    static let modelKeys = ["c211", "c236", "c281", "c281_p", "c589", "c589_p", "cd569",
                            "s202", "s203", "s203_p", "s311", "s311_p", "s311mca"]

    static func resolveModel(seriesCode: String, saved: String) -> String {
        let s = saved.trimmingCharacters(in: .whitespaces)
        if !s.isEmpty && s != "auto" && modelKeys.contains(s) { return s }
        let raw = seriesCode.lowercased().trimmingCharacters(in: .whitespaces)
        if raw.isEmpty { return "c211" }
        let cands = [raw.replacingOccurrences(of: "-", with: "_").replacingOccurrences(of: "_", with: "_"),
                     raw.split(separator: "-").first.map(String.init) ?? raw,
                     raw.filter { $0.isLetter || $0.isNumber }]
        for c in cands where modelKeys.contains(c) { return c }
        var best: String?
        for m in modelKeys {
            for c in cands where c.hasPrefix(m) {
                if best == nil || m.count > best!.count { best = m }
            }
        }
        return best ?? "c211"
    }

    static func saveCommands(_ list: [String]) {
        defaults?.set(list, forKey: commandsKey)
    }

    static func commands() -> [String] {
        let d = defaults ?? UserDefaults.standard
        let list = d.stringArray(forKey: commandsKey) ?? []
        return list.isEmpty ? defaultCommands : list
    }

    static func saveCarName(_ name: String) {
        defaults?.set(name, forKey: nameKey)
    }

    static func carName() -> String {
        (defaults ?? UserDefaults.standard).string(forKey: nameKey) ?? ""
    }
}

/// 指令的中文名（小组件按钮标题、快捷指令里的说明都用它）
enum CarCommand {
    static let labels: [String: String] = [
        "UnLockDoor": "解锁", "LockDoor": "锁车", "OpenWindow": "开窗", "CloseWindow": "关窗",
        "WindowSlit": "留缝", "SkyWindowLiftUp": "天窗翘起", "OpenDormer": "天窗全开",
        "CloseDormer": "关天窗", "RemoteSearchCar": "寻车", "OpenEngine": "启动",
        "CloseEngine": "熄火", "FlashLight": "闪灯", "openAir": "开空调", "closeAir": "关空调",
    ]

    static func label(_ cmd: String) -> String { labels[cmd] ?? cmd }

    /// 小组件/快捷指令里能选的指令（顺序就是选择列表的顺序）
    static let all: [String] = [
        "UnLockDoor", "LockDoor", "OpenWindow", "CloseWindow", "WindowSlit",
        "SkyWindowLiftUp", "OpenDormer", "CloseDormer", "RemoteSearchCar",
        "OpenEngine", "CloseEngine", "FlashLight", "openAir", "closeAir",
    ]
}
