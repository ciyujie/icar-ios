import SwiftUI
import WidgetKit
import AppIntents
import UIKit

// MARK: - 时间线条目

struct CarStatusEntry: TimelineEntry {
    let date: Date
    let snap: CarGroup.Snapshot?
    let available: Bool
    var action: String? = nil
    // 小组件车模/车漆/背景在 extension 里解析好放进 entry；视图渲染时不再读 App Group
    var model: String = "c211"
    var paint: String = "white"
    // 背景：gray / color / white
    var backdrop: String = "gray"
    // 假透明壁纸裁切块（没有就是 nil，用上面的背景）
    var bgData: Data? = nil
    // 待确认的指令（小组件二次确认条）
    var pending: String? = nil
    // 四窗是否全关（nil = 还没拉到，按已关显示）
    var windowsClosed: Bool? = nil
}

private func carStatusPlaceholderEntry() -> CarStatusEntry {
    var s = CarGroup.Snapshot()
    s.carName = "岁岁长安"
    s.locked = true
    s.online = true
    s.time = "12:30"
    s.fuelPct = 62
    s.liter = 31
    s.range = 420
    s.odo = 12345
    s.modelKey = "c211"
    return CarStatusEntry(date: Date(), snap: s, available: true, model: "c211", paint: "white", backdrop: "gray")
}


/// 车况小组件 TimelineProvider
struct CarStatusProvider: TimelineProvider {
    func placeholder(in context: Context) -> CarStatusEntry { carStatusPlaceholderEntry() }

    func getSnapshot(in context: Context, completion: @escaping (CarStatusEntry) -> Void) {
        let snap = CarGroup.load()
        let model = CarGroup.modelStyle(snapshot: snap)
        let paint = CarGroup.carPaint()
        completion(CarStatusEntry(date: Date(), snap: snap, available: CarGroup.available,
                                  model: model, paint: paint,
                                  backdrop: CarGroup.backdropStyle(),
                                  bgData: CarGroup.widgetBackgroundData(),
                                  pending: CarGroup.pendingConfirm()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CarStatusEntry>) -> Void) {
        Task {
            var snap = CarGroup.load()
            // 每次重绘都拉一次最新车况：点完按钮系统会重跑 timeline，
            // 这样「车门已打开/已关闭」立刻跟着变，不用等 2 分钟缓存过期
            // 只有当 token 还没过期时才由小组件去拉数据：
            // 小组件进程写不进 Keychain，它一刷新就会把 refresh_token 换掉，主 App 手里的旧 refresh 就失效 → 掉登录。
            // 快过期（2 小时内到期）时不刷，留给主 App 处理。
            // 注意：小组件扩展进程读不到 Keychain，Store.get("expiresAt") 返回 nil →
            // 以前把它当成 0 就把「token 新鲜」永远判成 false，组件再也不刷新车况。
            // 现在只有「明确读到过期时间"且"已经过期」才不刷。
            let expRaw = Store.get("expiresAt") ?? ""
            let expAt = Double(expRaw) ?? 0
            let tokenExpired = expAt > 0 && Date().timeIntervalSince1970 >= expAt - 120
            if CarIntentEngine.loggedIn() && !tokenExpired {
                if let fresh = try? await CarIntentEngine.refreshSnapshotQuiet() { snap = fresh }
                // 刚刚操作过（12 秒内有指令记录）：车端上报云端有 1~3 秒延迟，
                // 等 1.5 秒再拉一次，让「车门已打开/已关闭」马上跟上
                if CarGroup.lastAction(within: 12) != nil {
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    if let fresh = try? await CarIntentEngine.refreshSnapshotQuiet() { snap = fresh }
                }
            }
            // 拉完车况再解析车模/车漆，避免用刷新前的旧值
            let model = CarGroup.modelStyle(snapshot: snap)
            let paint = CarGroup.carPaint()
            let backdrop = CarGroup.backdropStyle()
            let bg = CarGroup.widgetBackgroundData()
            let action = CarGroup.lastAction(within: 12)
            let pending = CarGroup.pendingConfirm()
            let entry = CarStatusEntry(date: Date(), snap: snap, available: CarGroup.available,
                                       action: action, model: model, paint: paint, backdrop: backdrop,
                                       bgData: bg, pending: pending)
            var entries = [entry]
            if action != nil {
                // 12 秒后把操作反馈条去掉（不用等人点开 App）
                entries.append(CarStatusEntry(date: Date().addingTimeInterval(12), snap: snap,
                                              available: CarGroup.available, action: nil,
                                              model: model, paint: paint, backdrop: backdrop, bgData: bg, pending: pending))
            }
            if pending != nil {
                // 90 秒没确认就当过期，把确认条收掉
                entries.append(CarStatusEntry(date: Date().addingTimeInterval(90), snap: snap,
                                              available: CarGroup.available, action: nil,
                                              model: model, paint: paint, backdrop: backdrop, bgData: bg, pending: nil))
            }
            completion(Timeline(entries: entries, policy: .after(Date().addingTimeInterval(5 * 60))))
        }
    }
}

// MARK: - 颜色 / 液态玻璃背景（透明底 + 中性高光 + 细亮边，不再画四色光晕）

private extension Color {
    init(hex: String, alpha: Double = 1) {
        let h = hex.replacingOccurrences(of: "#", with: "")
        var n: UInt64 = 0
        Scanner(string: h).scanHexInt64(&n)
        let r = Double((n >> 16) & 0xFF) / 255
        let g = Double((n >> 8) & 0xFF) / 255
        let b = Double(n & 0xFF) / 255
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

/// Dock 同款毛玻璃：.ultraThinMaterial 由系统采样壁纸做模糊，再叠一层白色高光 + 细亮边。
/// 这是小组件里最接近 Dock 质感的写法（widget 自己拿不到壁纸像素，只能把材质交给系统渲染）。
private struct WidgetDockGlass: View {
    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
            // 白色底提亮：真机壁纸偏暗时玻璃不至于沉成灰块
            Color.white.opacity(0.14)
            LinearGradient(colors: [Color.white.opacity(0.34),
                                    Color.white.opacity(0.10),
                                    Color.white.opacity(0.02)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.white.opacity(0.46), lineWidth: 1)
        )
    }
}

/// 深色玻璃底：ultraThinMaterial 模糊 + 深色罩 + 顶部高光。
/// iOS 27 上 `glassEffect` 会渲染成白片压不住字，这里不用它，保证任何系统都是深色半透明。
private struct WidgetLiquidGlass: View {
    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
            // 深色罩：不管壁纸明暗，白字都压得住
            LinearGradient(colors: [Color(hex: "#243046").opacity(0.78),
                                    Color(hex: "#0C1220").opacity(0.86)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            // 顶部一道高光，做出玻璃的厚度感
            LinearGradient(colors: [Color.white.opacity(0.20),
                                    Color.white.opacity(0.05),
                                    Color.clear],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.white.opacity(0.30), lineWidth: 1)
        )
    }
}

/// 中性液态玻璃：深灰蓝玻璃底 + 白色高光 + 细亮边（不要四色光晕）。
/// 桌面小组件扩展拿不到壁纸，也没法自己做 backdrop-filter；公开 API 也清不掉系统底色
/// （`.containerBackground(.clear)` 在没被系统替换的环境下会落回白底），所以这里画一层
/// 可控的玻璃质感，白字深浅都清楚。
private struct WidgetGlassBackdrop: View {
    var body: some View {
        ZStack {
            // 中性深灰蓝玻璃底（不带彩色光晕）
            LinearGradient(colors: [Color(hex: "#222B3B"), Color(hex: "#111725")],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            // 左上到中间的白色玻璃反光
            LinearGradient(colors: [Color.white.opacity(0.20), Color.white.opacity(0.05), Color.white.opacity(0)],
                           startPoint: .topLeading, endPoint: UnitPoint(x: 0.55, y: 0.45))
            // 右下角一丝反射
            LinearGradient(colors: [Color.white.opacity(0), Color.white.opacity(0.08)],
                           startPoint: .center, endPoint: .bottomTrailing)
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(
                    LinearGradient(colors: [Color.white.opacity(0.55),
                                            Color.white.opacity(0.14),
                                            Color.white.opacity(0.08),
                                            Color.white.opacity(0.30)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 1)
        )
    }
}

/// 彩色光晕背景（旧版 v1.13 小组件同款）：深蓝底 + 四个彩色光晕 + 薄玻璃
private struct WidgetColorBackdrop: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: "#0A1024"), Color(hex: "#131C3C"), Color(hex: "#0A1024")],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [Color(hex: "#6094FF").opacity(0.82), .clear],
                           center: UnitPoint(x: 0.18, y: 0.12), startRadius: 0, endRadius: 150)
            RadialGradient(colors: [Color(hex: "#FF74C4").opacity(0.70), .clear],
                           center: UnitPoint(x: 0.84, y: 0.18), startRadius: 0, endRadius: 140)
            RadialGradient(colors: [Color(hex: "#40E2E0").opacity(0.58), .clear],
                           center: UnitPoint(x: 0.74, y: 0.86), startRadius: 0, endRadius: 160)
            RadialGradient(colors: [Color(hex: "#9E76FF").opacity(0.74), .clear],
                           center: UnitPoint(x: 0.22, y: 0.80), startRadius: 0, endRadius: 150)
            LinearGradient(colors: [Color.white.opacity(0.20), Color.white.opacity(0.03), Color.white.opacity(0.06)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .opacity(0.75)
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
            .stroke(Color.white.opacity(0.28), lineWidth: 1))
    }
}

/// 白色背景：白底 + 轻边框（文字用深色，见 WidgetPalette）
private struct WidgetWhiteBackdrop: View {
    var body: some View {
        LinearGradient(colors: [Color(hex: "#FFFFFF"), Color(hex: "#F1F3F7")],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(Color.black.opacity(0.06), lineWidth: 1))
    }
}

/// 背景：gray=中性玻璃，color=彩色光晕，white=白色；有假透明裁图时优先铺图
private struct WidgetBackdrop: View {
    var bgData: Data? = nil
    var style: String = "gray"

    @ViewBuilder
    var body: some View {
        if let d = bgData, let ui = UIImage(data: d) {
            GeometryReader { geo in
                Image(uiImage: ui)
                    .resizable()
                    .scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
            }
        } else {
            switch style {
            case "color": WidgetColorBackdrop()
            case "white": WidgetWhiteBackdrop()
            // gray / clear 都当透明处理：系统不铺底色，直接露壁纸
            default: Color.clear
            }
        }
    }
}

private struct WidgetSurface: ViewModifier {
    var bgData: Data? = nil
    var style: String = "gray"

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 17.0, *) {
            // 无论 App 里选灰/彩/白，统一铺深色玻璃
            content
                .shadow(color: Color.black.opacity(0.32), radius: 3, y: 1)
                .containerBackground(for: .widget) { WidgetLiquidGlass() }
        } else {
            content.padding(14).background(WidgetLiquidGlass())
        }
    }
}

private extension View {
    func widgetSurface(bgData: Data? = nil, style: String = "gray") -> some View {
        modifier(WidgetSurface(bgData: bgData, style: style))
    }
}

// MARK: - 小组件（布局照安卓 widget_car.xml：上半车况 + 车模，下半四个图标按钮）

struct CarStatusWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CarStatusWidget", provider: CarStatusProvider()) { entry in
            CarStatusEntryView(entry: entry)
        }
        .configurationDisplayName("车况")
        .description("和安卓一样：油量/续航/车锁 + 车模 + 解锁/锁车/空调/启动四个按钮")
        .supportedFamilies([.systemMedium])
    }
}

struct CarStatusEntryView: View {
    let entry: CarStatusEntry

    // 背景已固定为深色玻璃，文字恒用浅色（不再跟随 App 里选白色）
    private var isWhite: Bool { false }
    /// 透明态（gray 已当透明用，clear 同名兼容）
    private var isClear: Bool { entry.backdrop == "gray" || entry.backdrop == "clear" }
    private var cText: Color { isWhite ? Color(hex: "#141A26") : .white }
    // 玻璃上用纯白 + 透明度分级，避免灰字糊在亮底上看不清
    private var cSub: Color { isWhite ? Color(hex: "#3C4557") : (isClear ? Color.white.opacity(0.94) : Color(hex: "#C9D2E3")) }
    private var cDim: Color { isWhite ? Color(hex: "#5F6879") : (isClear ? Color.white.opacity(0.86) : Color(hex: "#98A0B0")) }
    private var cFaint: Color { isWhite ? Color(hex: "#7A8292") : (isClear ? Color.white.opacity(0.74) : Color(hex: "#8A90A0")) }
    private var cLine: Color { isWhite ? Color.black.opacity(0.09) : (isClear ? Color.white.opacity(0.20) : Color.white.opacity(0.08)) }
    private var cChip: Color { isWhite ? Color.black.opacity(0.06) : (isClear ? Color.white.opacity(0.20) : Color.white.opacity(0.12)) }
    private var cChipLine: Color { isWhite ? Color.black.opacity(0.12) : (isClear ? Color.white.opacity(0.34) : Color.white.opacity(0.18)) }
    private var cTrack: Color { isWhite ? Color.black.opacity(0.10) : (isClear ? Color.white.opacity(0.30) : Color.white.opacity(0.14)) }

    var body: some View {
        content(entry.snap)
            .overlay(alignment: .top) {
                if let act = entry.action {
                    Text(actionText(act))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Color.black.opacity(0.55), in: Capsule())
                        .padding(.top, 3)
                }
            }
            .overlay {
                if #available(iOS 17.0, *), let pending = entry.pending {
                    WidgetConfirmOverlay(pending: pending)
                }
            }
            .widgetSurface(bgData: entry.bgData, style: entry.backdrop)
    }

    /// 引擎记下来的是「已下发：解锁」，但 ChangAnAPI.exec 内部已经轮询到回执了，
    /// 这里翻成结果口吻（解锁 成功），别让成功了还写着"已下发"。
    private func actionText(_ raw: String) -> String {
        for p in ["已下发：", "已下发:"] where raw.hasPrefix(p) {
            return String(raw.dropFirst(p.count)) + " 成功"
        }
        return raw
    }

    private func content(_ s: CarGroup.Snapshot?) -> some View {
        GeometryReader { geo in
        VStack(spacing: 0) {
            // 上半：左边车况，右边车图 + 油量/总里程
            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    // 车门状态：锁着=车门已关闭（绿），解锁=车门已打开（红）
                    HStack(spacing: 5) {
                        Circle()
                            .fill(doorClosed ? Color(hex: "#1E9C57") : Color(hex: "#D8332A"))
                            .frame(width: 9, height: 9)
                        Text(doorClosed ? "车门已关闭" : "车门已打开")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(doorClosed ? Color(hex: "#1E9C57") : Color(hex: "#D8332A"))
                    }

                    // 剩余续航
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(s?.range ?? 0)")
                            .font(.system(size: 28, weight: .bold))
                            .foregroundColor(cText)
                        Text("km").font(.system(size: 11)).foregroundColor(Color(hex: "#7FD3FF"))
                        Text("剩余续航").font(.system(size: 10)).foregroundColor(Color(hex: "#9FE0FF"))
                    }
                    .padding(.top, 2)

                    // 车内 / 车外 / 空调
                    if let s = s {
                        Text("车内 \(s.tempIn)° · 车外 \(s.tempOut)° · 空调 \(s.acOn ? "开" : "关") \(s.acTemp)°")
                            .font(.system(size: 10))
                            .foregroundColor(Color(hex: "#A9D6FF"))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .padding(.top, 3)
                    }
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 0) {
                    // 车图放大到 160×58（油量+总里程合并成一行，把纵向空间让给车）
                    carImage(entry.model, entry.paint)
                        .frame(width: 160, height: 58)
                    (Text("油量 \(numText(s?.liter ?? 0)) L")
                        .foregroundColor(Color(hex: "#FFB86B"))
                     + Text("  ·  ").foregroundColor(Color(hex: "#8A97AC"))
                     + Text("总里程 \(odoText(s)) km")
                        .foregroundColor(Color(hex: "#8FC7FF")))
                        .font(.system(size: 9.5))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }

            Spacer(minLength: 0)

            // 五个按钮：开锁 / 闭锁 / 关窗 / 留缝 / 点火
            HStack(spacing: 6) {
                ForEach(Array(slots().enumerated()), id: \.offset) { item in
                    slot(item.element)
                }
            }
            .frame(height: 40)

            Text("更新于 \(s?.time ?? "--:--") · 点击控车")
                .font(.system(size: 9))
                .foregroundColor(Color(hex: "#B9C6DA"))
                .padding(.top, 3)
        }
        .frame(width: geo.size.width, height: geo.size.height)
        .offset(y: 9)
        }
        .widgetURL(CarURL.openApp())
    }

    /// 车门是否关着（取车况快照里的 locked）
    private var doorClosed: Bool { entry.snap?.locked ?? true }

    /// 数字转文本：去掉浮点尾巴（34.000000 → 34，30.25 → 30.3）
    private func numText(_ v: Double) -> String {
        let r = (v * 10).rounded() / 10
        return r == r.rounded() ? String(format: "%.0f", r) : String(format: "%.1f", r)
    }

    /// 总里程带一位小数
    private func odoText(_ s: CarGroup.Snapshot?) -> String {
        let v = Double(s?.odo ?? 0)
        return v == floor(v) ? "\(Int(v))" : String(format: "%.1f", v)
    }

    // MARK: 车模（按车型 + 车漆取预渲染图）

    @ViewBuilder
    private func carImage(_ model: String, _ paint: String) -> some View {
        if let ui = Self.carImage(model: model, paint: paint) {
            Image(uiImage: ui)
                .resizable()
                .scaledToFit()
                .shadow(color: isWhite ? Color.black.opacity(0.28) : .clear, radius: 6, y: 3)
        } else {
            Color.clear
        }
    }

    /// 小组件车图：appex 资源目录里的 <model>_<paint>（13 车型 × 6 车漆），没有就退回 <model>（白漆）
    static func carImage(model: String, paint: String) -> UIImage? {
        // 自定义车图（把 PNG 放进 CarWidget/Assets.xcassets/cs75plus_car.imageset）
        UIImage(named: "cs75plus_car")
            ?? UIImage(named: "\(model)_\(paint)")
            ?? UIImage(named: model)
    }

    // MARK: 底部四个按钮：解锁 / 锁车 / 空调 / 启动（同安卓 CMDS）

    private func slots() -> [CarCommandOption] {
        // 按设计稿固定五个：开锁 / 闭锁 / 关窗 / 留缝 / 点火
        [.unlock, .lock, .closeWindow, .windowSlit, .engineOn]
    }

    @ViewBuilder
    private func slot(_ c: CarCommandOption) -> some View {
        if #available(iOS 17.0, *) {
            // 原版行为：WidgetCommandIntent（二次确认关着时点一下直接下发）
            Button(intent: WidgetCommandIntent(command: c)) {
                slotLabel(c)
            }
            .buttonStyle(.plain)
        } else {
            // iOS 16 系统不支持小组件交互按钮：只能显示图标，点整个小组件会打开 App
            slotLabel(c)
        }
    }

    private func slotLabel(_ c: CarCommandOption) -> some View {
        VStack(spacing: 3) {
            Image(systemName: iconName(c))
                .font(.system(size: 14, weight: .semibold))
            Text(CarCommand.label(c.rawValue))
                .font(.system(size: 9, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .foregroundColor(isClear ? .white : slotTint(c))
        .padding(.bottom, 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(isClear ? slotTint(c).opacity(0.74)
                              : slotTint(c).opacity(isWhite ? 0.14 : 0.20))
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .stroke(isClear ? Color.white.opacity(0.30)
                                        : slotTint(c).opacity(isWhite ? 0.30 : 0.38), lineWidth: 1)
                )
        )
        .contentShape(Rectangle())
    }

    /// 每个按钮自己的颜色：解锁橙、锁车绿、空调蓝、启动红
    private func slotTint(_ c: CarCommandOption) -> Color {
        switch c {
        case .unlock:                   return Color(hex: "#FF9E3D")   // 橙
        case .lock:                     return Color(hex: "#34C759")   // 绿
        case .openWindow, .closeWindow: return Color(hex: "#FF5A5A")   // 红
        case .windowSlit:               return Color(hex: "#3DA9FC")   // 蓝
        case .engineOn, .engineOff:     return Color(hex: "#C9A2FF")   // 紫
        case .acOn, .acOff:             return Color(hex: "#5AC8FA")   // 青
        case .findCar, .flashLight:     return Color(hex: "#FFD60A")
        default:                        return cText
        }
    }

    private func iconName(_ c: CarCommandOption) -> String {
        switch c {
        case .unlock: return "lock.open.fill"
        case .lock: return "lock.fill"
        case .openWindow:  return "arrow.up.to.line"
        case .closeWindow: return "arrow.down.to.line"
        case .windowSlit:  return "arrow.up.and.down"
        case .sunroofTilt, .sunroofOpen, .sunroofClose: return "square.topthird.inset.filled"
        case .findCar: return "location.fill"
        case .engineOn, .engineOff: return "power"
        case .flashLight: return "light.max"
        case .acOn, .acOff: return "snowflake"
        }
    }
}

// MARK: - 小组件 2：快捷控车（四个按钮；没 App Group 时点按钮打开 App 执行）

struct CarQuickWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CarQuickWidget", provider: CarStatusProvider()) { entry in
            CarQuickEntryView(entry: entry)
        }
        .configurationDisplayName("快捷控车")
        .description("解锁 / 锁车 / 空调 / 启动，四个快捷按钮")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct CarQuickEntryView: View {
    let entry: CarStatusEntry

    private var isWhite: Bool { entry.backdrop == "white" }
    /// 透明态（gray 已当透明用，clear 同名兼容）
    private var isClear: Bool { entry.backdrop == "gray" || entry.backdrop == "clear" }
    private var cText: Color { isWhite ? Color(hex: "#141A26") : .white }
    private var cSub: Color { isWhite ? Color(hex: "#3C4557") : Color(hex: "#C9D2E3") }
    private var cButton: Color { isWhite ? Color.black.opacity(0.06) : Color.white.opacity(0.10) }

    private var cmds: [CarCommandOption] {
        let list = CarGroup.commands().prefix(4).compactMap { CarCommandOption(rawValue: $0) }
        return list.isEmpty ? [.unlock, .lock, .acOn, .engineOn] : Array(list)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(entry.snap?.carName.isEmpty == false ? (entry.snap?.carName ?? "") : "快捷控车")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(cText)
                    .lineLimit(1)
                Spacer()
                if let s = entry.snap {
                    Text(s.locked ? "已锁车" : "未锁车")
                        .font(.system(size: 10)).foregroundColor(cSub)
                }
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                ForEach(Array(cmds.enumerated()), id: \.offset) { item in
                    quickButton(item.element)
                }
            }
            Spacer(minLength: 0)
        }
        .widgetURL(CarURL.openApp())
        .widgetSurface(style: entry.backdrop)
        .overlay {
            if #available(iOS 17.0, *), let pending = entry.pending {
                WidgetConfirmOverlay(pending: pending)
            }
        }
    }

    @ViewBuilder
    private func quickButton(_ c: CarCommandOption) -> some View {
        if #available(iOS 17.0, *) {
            Button(intent: WidgetCommandIntent(command: c)) { label(c) }
                .buttonStyle(.plain)
        } else {
            label(c)
        }
    }

    private func label(_ c: CarCommandOption) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon(c)).font(.system(size: 13, weight: .semibold))
            Text(CarCommand.label(c.rawValue)).font(.system(size: 12, weight: .semibold))
        }
        .foregroundColor(isClear ? .white : quickTint(c))
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isClear ? quickTint(c).opacity(0.74)
                              : quickTint(c).opacity(isWhite ? 0.14 : 0.20))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(isClear ? Color.white.opacity(0.30)
                                : quickTint(c).opacity(isWhite ? 0.30 : 0.38), lineWidth: 1)
        )
        .contentShape(Rectangle())
    }

    private func quickTint(_ c: CarCommandOption) -> Color {
        switch c {
        case .unlock, .openWindow:  return Color(hex: "#FF9E3D")
        case .lock, .closeWindow:   return Color(hex: "#34C759")
        case .acOn, .acOff:         return Color(hex: "#3DA9FC")
        case .engineOn, .engineOff: return Color(hex: "#FF5A5A")
        case .findCar, .flashLight: return Color(hex: "#C9A2FF")
        default:                    return cText
        }
    }

    private func icon(_ c: CarCommandOption) -> String {
        switch c {
        case .unlock: return "lock.open.fill"
        case .lock: return "lock.fill"
        case .openWindow:  return "arrow.up.to.line"
        case .closeWindow: return "arrow.down.to.line"
        case .windowSlit:  return "arrow.up.and.down"
        case .sunroofTilt, .sunroofOpen, .sunroofClose: return "square.topthird.inset.filled"
        case .findCar: return "location.fill"
        case .engineOn, .engineOff: return "power"
        case .flashLight: return "light.max"
        case .acOn, .acOff: return "snowflake"
        }
    }
}

// MARK: - 小组件二次确认（iOS 17+，App 里「操作二次确认」开着时出现）

@available(iOS 17.0, *)
private struct WidgetConfirmOverlay: View {
    let pending: String

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color.black.opacity(0.62))
            VStack(spacing: 8) {
                Text("确认\(CarCommand.label(pending))？")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
                HStack(spacing: 10) {
                    Button(intent: WidgetCancelIntent()) {
                        Text("取消")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(width: 66, height: 30)
                            .background(Color.white.opacity(0.18), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    Button(intent: WidgetConfirmIntent()) {
                        Text("确认")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(width: 66, height: 30)
                            .background(Color(hex: "#3D7BFF"), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}


// MARK: - 入口

@main
struct CarWidgetBundle: WidgetBundle {
    var body: some Widget {
        CarStatusWidget()
        CarQuickWidget()
    }
}
