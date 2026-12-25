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
            // 小组件自己用登录态拉一次车况（快照超过 2 分钟或还没有快照时），拉不到就用缓存的旧快照
            let stale = snap == nil || (Date().timeIntervalSince1970 - (snap?.updated ?? 0) > 120)
            if stale && CarIntentEngine.loggedIn() {
                if let fresh = try? await CarIntentEngine.refreshSnapshotQuiet() { snap = fresh }
            }
            // 拉完车况再解析车模/车漆，避免用刷新前的旧值
            let model = CarGroup.modelStyle(snapshot: snap)
            let paint = CarGroup.carPaint()
            let backdrop = CarGroup.backdropStyle()
            let bg = CarGroup.widgetBackgroundData()
            let action = CarGroup.lastAction()
            let pending = CarGroup.pendingConfirm()
            let entry = CarStatusEntry(date: Date(), snap: snap, available: CarGroup.available,
                                       action: action, model: model, paint: paint, backdrop: backdrop,
                                       bgData: bg, pending: pending)
            var entries = [entry]
            if action != nil {
                // 45 秒后把操作反馈条去掉（不用等人点开 App）
                entries.append(CarStatusEntry(date: Date().addingTimeInterval(45), snap: snap,
                                              available: CarGroup.available, action: nil,
                                              model: model, paint: paint, backdrop: backdrop, bgData: bg, pending: pending))
            }
            if pending != nil {
                // 90 秒没确认就当过期，把确认条收掉
                entries.append(CarStatusEntry(date: Date().addingTimeInterval(90), snap: snap,
                                              available: CarGroup.available, action: nil,
                                              model: model, paint: paint, backdrop: backdrop, bgData: bg, pending: nil))
            }
            completion(Timeline(entries: entries, policy: .after(Date().addingTimeInterval(15 * 60))))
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
            default: WidgetGlassBackdrop()
            }
        }
    }
}

private struct WidgetSurface: ViewModifier {
    var bgData: Data? = nil
    var style: String = "gray"

    @ViewBuilder
    func body(content: Content) -> some View {
        // 边距由视图自己加（padding 14），这样确认遮罩能铺满整个小组件；
        // iOS 17 的配置用了 contentMarginsDisabled()，不会再多一层系统边距
        if #available(iOS 17.0, *) {
            content.containerBackground(for: .widget) { WidgetBackdrop(bgData: bgData, style: style) }
        } else {
            content.background(WidgetBackdrop(bgData: bgData, style: style))
        }
    }
}

private extension View {
    func widgetSurface(bgData: Data? = nil, style: String = "gray") -> some View {
        modifier(WidgetSurface(bgData: bgData, style: style))
    }
}

// MARK: - 小组件（布局照安卓 widget_car.xml：上半车况 + 车模，下半四个图标按钮）

private func carStatusConfiguration() -> some WidgetConfiguration {
    StaticConfiguration(kind: "CarStatusWidget", provider: CarStatusProvider()) { entry in
        CarStatusEntryView(entry: entry)
    }
    .configurationDisplayName("车况")
    .description("和安卓一样：油量/续航/车锁 + 车模 + 解锁/锁车/空调/启动四个按钮")
    .supportedFamilies([.systemMedium])
}

struct CarStatusWidget: Widget {
    var body: some WidgetConfiguration { carStatusConfiguration() }
}

/// iOS 17：关掉系统默认内容边距，改由视图自己 padding(14)，这样确认遮罩能铺满整个小组件
@available(iOS 17.0, *)
struct CarStatusWidget17: Widget {
    var body: some WidgetConfiguration { carStatusConfiguration().contentMarginsDisabled() }
}

struct CarStatusEntryView: View {
    let entry: CarStatusEntry

    // 白色背景下文字/图标/分隔线换深色，其余背景保持浅色
    private var isWhite: Bool { entry.backdrop == "white" }
    private var cText: Color { isWhite ? Color(hex: "#141A26") : .white }
    private var cSub: Color { isWhite ? Color(hex: "#3C4557") : Color(hex: "#C9D2E3") }
    private var cDim: Color { isWhite ? Color(hex: "#5F6879") : Color(hex: "#98A0B0") }
    private var cFaint: Color { isWhite ? Color(hex: "#7A8292") : Color(hex: "#8A90A0") }
    private var cLine: Color { isWhite ? Color.black.opacity(0.09) : Color.white.opacity(0.08) }
    private var cChip: Color { isWhite ? Color.black.opacity(0.06) : Color.white.opacity(0.12) }
    private var cChipLine: Color { isWhite ? Color.black.opacity(0.12) : Color.white.opacity(0.18) }
    private var cTrack: Color { isWhite ? Color.black.opacity(0.10) : Color.white.opacity(0.14) }

    var body: some View {
        content(entry.snap)
            .overlay(alignment: .top) {
                if let act = entry.action {
                    Text(act)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Color.black.opacity(0.55), in: Capsule())
                        .padding(.top, 6)
                }
            }
            .padding(14)
            .overlay {
                if #available(iOS 17.0, *), let pending = entry.pending {
                    WidgetConfirmOverlay(pending: pending)
                }
            }
            .widgetSurface(bgData: entry.bgData, style: entry.backdrop)
    }

    private func content(_ s: CarGroup.Snapshot?) -> some View {
        VStack(spacing: 0) {
            // 上半：左边车况，右边车模
            ZStack {
                HStack(alignment: .center) {
                    head(s)
                    Spacer(minLength: 0)
                }
                HStack {
                    Spacer(minLength: 0)
                    carImage(entry.model, entry.paint)
                        .frame(width: 165, height: 112)
                }
            }
            .frame(maxHeight: .infinity)

            Rectangle().fill(cLine).frame(height: 1)

            // 下半：四个图标按钮（46pt 高）
            HStack(spacing: 0) {
                ForEach(Array(slots().enumerated()), id: \.offset) { item in
                    slot(item.element)
                    if item.offset < 3 {
                        Rectangle().fill(cLine).frame(width: 1)
                    }
                }
            }
            .frame(height: 46)
        }
        .widgetURL(CarURL.openApp())
    }

    // MARK: 左上车况

    private func head(_ s: CarGroup.Snapshot?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .bottom, spacing: 0) {
                Text(s == nil ? "--" : "\(s?.fuelPct ?? 0)")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundColor(cText)
                Text("%")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(cSub)
                    .padding(.horizontal, 3).padding(.vertical, 2)
                    .background(cChip, in: RoundedRectangle(cornerRadius: 5))
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(cChipLine, lineWidth: 1))
                    .padding(.leading, 2).padding(.bottom, 3)
                if let s = s, s.range > 0 {
                    Text("\(s.range)km")
                        .font(.system(size: 12))
                        .foregroundColor(cDim)
                        .padding(.leading, 6).padding(.bottom, 3)
                }
            }

            // 进度条 120x4，填充 #3D7BFF
            ZStack(alignment: .leading) {
                Capsule().fill(cTrack)
                    .frame(width: 120, height: 4)
                Capsule().fill(Color(hex: "#3D7BFF"))
                    .frame(width: 120 * CGFloat(max(0, min(100, s?.fuelPct ?? 0))) / 100, height: 4)
            }
            .padding(.top, 6)

            if let s = s {
                HStack(spacing: 4) {
                    Image(systemName: s.locked ? "lock.fill" : "lock.open.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(cSub)
                    Text(s.locked ? "已锁车" : "未锁车")
                        .font(.system(size: 11))
                        .foregroundColor(cSub)
                    Text("  ·  ")
                        .font(.system(size: 11))
                        .foregroundColor(cFaint)
                    Text(s.time.isEmpty ? "--" : s.time)
                        .font(.system(size: 11))
                        .foregroundColor(cFaint)
                }
                .padding(.top, 7)
            } else {
                Text(entry.available ? "打开 App 同步车况" : "点这里打开 App 同步车况")
                    .font(.system(size: 11))
                    .foregroundColor(cFaint)
                    .padding(.top, 7)
            }
        }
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
        UIImage(named: "\(model)_\(paint)") ?? UIImage(named: model)
    }

    // MARK: 底部四个按钮：解锁 / 锁车 / 空调 / 启动（同安卓 CMDS）

    private func slots() -> [CarCommandOption] {
        let cmds = CarGroup.commands().prefix(4).compactMap { CarCommandOption(rawValue: $0) }
        return cmds.isEmpty ? [.unlock, .lock, .acOn, .engineOn] : Array(cmds)
    }

    @ViewBuilder
    private func slot(_ c: CarCommandOption) -> some View {
        if #available(iOS 17.0, *) {
            // 直接执行/二次确认（WidgetCommandIntent：开着二次确认时先在组件里出 确认/取消）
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
        Image(systemName: iconName(c))
            .font(.system(size: 20, weight: .medium))
            .foregroundColor(cText)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
    }

    private func iconName(_ c: CarCommandOption) -> String {
        switch c {
        case .unlock: return "lock.open.fill"
        case .lock: return "lock.fill"
        case .openWindow, .closeWindow, .windowSlit: return "rectangle.split.2x1"
        case .sunroofTilt, .sunroofOpen, .sunroofClose: return "square.topthird.inset.filled"
        case .findCar: return "location.fill"
        case .engineOn, .engineOff: return "power"
        case .flashLight: return "light.max"
        case .acOn, .acOff: return "snowflake"
        }
    }
}

// MARK: - 小组件 2：快捷控车（四个按钮；没 App Group 时点按钮打开 App 执行）

private func carQuickConfiguration() -> some WidgetConfiguration {
    StaticConfiguration(kind: "CarQuickWidget", provider: CarStatusProvider()) { entry in
        CarQuickEntryView(entry: entry)
    }
    .configurationDisplayName("快捷控车")
    .description("解锁 / 锁车 / 空调 / 启动，四个快捷按钮")
    .supportedFamilies([.systemSmall, .systemMedium])
}

struct CarQuickWidget: Widget {
    var body: some WidgetConfiguration { carQuickConfiguration() }
}

/// iOS 17：同车况组件，关掉系统默认内容边距，确认遮罩铺满
@available(iOS 17.0, *)
struct CarQuickWidget17: Widget {
    var body: some WidgetConfiguration { carQuickConfiguration().contentMarginsDisabled() }
}

struct CarQuickEntryView: View {
    let entry: CarStatusEntry

    private var isWhite: Bool { entry.backdrop == "white" }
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
                        .font(.system(size: 11)).foregroundColor(cSub)
                }
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                ForEach(Array(cmds.enumerated()), id: \.offset) { item in
                    quickButton(item.element)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .widgetURL(CarURL.openApp())
        .overlay {
            if #available(iOS 17.0, *), let pending = entry.pending {
                WidgetConfirmOverlay(pending: pending)
            }
        }
        .widgetSurface(style: entry.backdrop)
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
        .foregroundColor(cText)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(cButton, in: RoundedRectangle(cornerRadius: 10))
        .contentShape(Rectangle())
    }

    private func icon(_ c: CarCommandOption) -> String {
        switch c {
        case .unlock: return "lock.open.fill"
        case .lock: return "lock.fill"
        case .openWindow, .closeWindow, .windowSlit: return "rectangle.split.2x1"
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
            // 铺满整个小组件（外框圆角由小组件容器裁切）
            Color.black.opacity(0.62)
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
        widgets()
    }

    // iOS 17 用关掉系统内容边距的版本（确认遮罩能铺满整个小组件）；iOS 16 保持原版
    func widgets() -> some Widget {
        if #available(iOS 17.0, *) {
            return WidgetBundleBuilder.buildBlock(CarStatusWidget17(), CarQuickWidget17())
        } else {
            return WidgetBundleBuilder.buildBlock(CarStatusWidget(), CarQuickWidget())
        }
    }
}
