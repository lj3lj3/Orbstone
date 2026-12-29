//
//  SettingsView.swift
//  Orbit
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 设置窗口。
///
/// 独立于 SwiftUI 的 `Settings` 场景存在，这样菜单栏菜单里的「设置…」在应用没有
/// 任何窗口、也没有 Dock 图标的情况下也能把窗口叫出来。
final class SettingsWindowController: NSWindowController {
    static let shared = SettingsWindowController()

    private init() {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: SettingsView.preferredSize),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = NSLocalizedString("prefs.windowTitle", comment: "Settings window title")
        // 关掉窗口只是把它藏起来；这个控制器是单例，窗口被释放就再也打不开了。
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: SettingsView())
        window.center()
        super.init(window: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("SettingsWindowController is not restorable from a nib.")
    }

    func show() {
        /* 菜单栏应用没有 Dock 图标，普通 activate 不会把窗口带到别的 App 前面 */
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
    }
}

struct SettingsView: View {
    static let preferredSize = CGSize(width: 600, height: 500)

    /// 两个设置入口（菜单栏的窗口和系统的「设置…」场景）共用这一份状态。各建一份
    /// 的话，一边改了另一边还拿着旧值，下次改别的项就会把它写回去。
    @ObservedObject private var model = SettingsModel.shared
    @State private var selectedTab = SettingsTab.charmstone
    @State private var systemAccentColor = OrbitPreferences.systemAccentColor

    private var accentColor: Color {
        model.usesSystemAccentColor ? systemAccentColor : model.accentColor
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            GeneralSettingsPane(model: model)
                .tabItem {
                    Label("prefs.tab.general", systemImage: "gearshape")
                }
                .tag(SettingsTab.general)

            ShortcutSettingsPane(model: model)
                .tabItem {
                    Label("prefs.tab.shortcuts", systemImage: "command")
                }
                .tag(SettingsTab.shortcuts)

            AppearanceSettingsPane(model: model, accentColor: accentColor)
                .tabItem {
                    Label("prefs.tab.appearance", systemImage: "paintbrush")
                }
                .tag(SettingsTab.appearance)

            CharmstoneSettingsPane(model: model, accentColor: accentColor)
                .tabItem {
                    Label("槽位", systemImage: "square.grid.3x3")
                }
                .tag(SettingsTab.charmstone)
        }
        .tint(accentColor)
        .frame(width: Self.preferredSize.width, height: Self.preferredSize.height)
        .onAppear { model.reload() }
        .onReceive(NotificationCenter.default.publisher(for: NSColor.systemColorsDidChangeNotification)) { _ in
            systemAccentColor = OrbitPreferences.systemAccentColor
        }
    }
}

private enum SettingsTab: Hashable {
    case general
    case shortcuts
    case appearance
    case charmstone
}

// MARK: - General

private struct GeneralSettingsPane: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        Form {
            Section {
                AccessibilityStatusRow(model: model)
                InputMonitoringStatusRow()
            }

            Section {
                Picker("prefs.language.picker", selection: $model.appLanguage) {
                    Text("language.system").tag(String?.none)
                    Divider()
                    ForEach(AppLanguage.supported, id: \.self) { code in
                        // 语言名用它自己的写法，不跟着界面语言走 —— 见 AppLanguage.autonym。
                        Text(AppLanguage.autonym(code)).tag(String?.some(code))
                    }
                }
                .pickerStyle(.menu)

                if model.languageNeedsRestart {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "arrow.clockwise.circle.fill")
                            .foregroundStyle(.orange)

                        VStack(alignment: .leading, spacing: 6) {
                            Text("prefs.language.restartNote")
                            Button("prefs.language.restart") {
                                model.restart()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            // 新实例没起来时旧的不会退，所以这里说的是"还没换过去"，
                            // 而不是"Orbit 已经没了"。
                            if model.restartFailed {
                                Label("prefs.language.restartFailed", systemImage: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.secondary)
                                    .font(.caption)
                            }
                        }
                    }
                    .font(.callout)
                }
            } header: {
                Text("prefs.group.language")
            }

            Section {
                Toggle("prefs.startup.launchAtLogin", isOn: $model.launchAtLogin)
                Toggle("prefs.startup.showWelcome", isOn: $model.showWelcomeOnLaunch)
                    .help(Text("prefs.startup.showWelcome.note"))
            }
        }
        .formStyle(.grouped)
    }
}

private struct AccessibilityStatusRow: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: model.hasAccessibility
                ? "checkmark.circle.fill"
                : "exclamationmark.triangle.fill")
            .foregroundStyle(model.hasAccessibility ? .green : .orange)

            Text(model.hasAccessibility ? "prefs.access.granted" : "prefs.access.missing")
                .foregroundStyle(.secondary)

            Spacer()

            if !model.hasAccessibility {
                Button("prefs.access.grant") {
                    SystemSettingsLink.accessibility.open()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .font(.callout)
    }
}

/// 触控板接触帧属于 Input Monitoring，权限状态直接问 IOKit；样式与辅助功能那行一致。
private struct InputMonitoringStatusRow: View {
    @State private var granted = TrackpadGestureMonitor.inputMonitoringGranted

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: granted
                    ? "checkmark.circle.fill"
                    : "exclamationmark.triangle.fill")
                .foregroundStyle(granted ? .green : .orange)

                Text(granted ? "prefs.inputMonitoring.granted" : "prefs.inputMonitoring.missing")
                    .foregroundStyle(.secondary)

                Spacer()

                if !granted {
                    Button("prefs.access.grant") {
                        /* 先让 TCC 把 Orbit 列进输入监控列表，再打开对应面板给用户打勾 */
                        TrackpadGestureMonitor.requestInputMonitoring()
                        SystemSettingsLink.inputMonitoring.open()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            if !granted {
                Text("prefs.inputMonitoring.note")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.callout)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            granted = TrackpadGestureMonitor.inputMonitoringGranted
        }
    }
}

// MARK: - Shortcuts

private struct ShortcutSettingsPane: View {
    @ObservedObject var model: SettingsModel
    @AppStorage("charmstone.arrowKeysDisplays") private var arrowKeysDisplays = true
    @AppStorage(CharmstoneConfig.ijklDirectionsKey, store: OrbitPreferences.store) private var ijklDirections = false

    /// Charmstone 唤出组合的字形，来源是 CharmstoneConfig.summonFlags。
    private var modifierGlyph: String {
        let flags = CharmstoneConfig.summonFlags
        var glyph = ""
        if flags.contains(.maskCommand) { glyph += "⌘" }
        if flags.contains(.maskAlternate) { glyph += "⌥" }
        if flags.contains(.maskControl) { glyph += "⌃" }
        if flags.contains(.maskShift) { glyph += "⇧" }
        return glyph
    }

    var body: some View {
        Form {
            Section {
                Toggle("prefs.trigger.letterKeys", isOn: $model.letterShortcutsEnabled)
                SettingsNote("prefs.trigger.letterKeys.note")
                Toggle("prefs.trigger.numberKeys", isOn: $model.numericShortcutsEnabled)
                SettingsNote("prefs.trigger.numberKeys.note")

                Picker("prefs.ring.openingBehavior", selection: $model.ringOpeningBehavior) {
                    ForEach(RingOpeningBehavior.allCases) { behavior in
                        Text(behavior.localizedName).tag(behavior)
                    }
                }
                .pickerStyle(.menu)
                SettingsNote("prefs.ring.openingBehavior.note")

                Toggle("prefs.ring.instantOpening", isOn: $model.instantRingOpening)
                SettingsNote("prefs.ring.instantOpening.note")
            } header: {
                Text("prefs.group.trigger")
            } footer: {
                Text("prefs.trigger.keysNote")
            }

            Section {
                ForEach(cheatSheetEntries(model: model)) { entry in
                    SettingsHintRow(systemImage: entry.systemImage, text: entry.text)
                }
            } header: {
                Text("prefs.group.cheatSheet")
            }
        }
        .formStyle(.grouped)
    }

    private func cheatSheetEntries(model: SettingsModel) -> [CheatSheetEntry] {
        let summonHint = arrowKeysDisplays ? "prefs.hint.holdAndArrow" : "prefs.hint.hold"
        var entries: [CheatSheetEntry] = [
            CheatSheetEntry(systemImage: "hand.tap", text: hint(summonHint, modifierGlyph)),
            CheatSheetEntry(systemImage: "arrow.up.arrow.down", text: hint("prefs.hint.move")),
        ]
        if ijklDirections {
            entries.append(CheatSheetEntry(systemImage: "keyboard", text: "I ↑ · J ← · K ↓ · L →"))
        }
        if model.letterShortcutsEnabled {
            entries.append(CheatSheetEntry(systemImage: "character", text: hint("prefs.hint.letters")))
        }
        if model.numericShortcutsEnabled {
            entries.append(CheatSheetEntry(systemImage: "number", text: hint("prefs.hint.numbers")))
        }
        entries.append(CheatSheetEntry(
            systemImage: "rectangle.portrait.and.arrow.right",
            text: hint("prefs.hint.release")
        ))
        return entries
    }

    private func hint(_ key: String, _ arguments: CVarArg...) -> String {
        let template = NSLocalizedString(key, comment: "Settings shortcut reference line")
        return arguments.isEmpty ? template : String(format: template, arguments: arguments)
    }
}

// MARK: - Appearance

private struct AppearanceSettingsPane: View {
    @ObservedObject var model: SettingsModel
    let accentColor: Color

    var body: some View {
        Form {
            Section {
                Picker("prefs.appearance.placement", selection: $model.ringPlacement) {
                    ForEach(RingPlacement.allCases) { placement in
                        Text(placement.localizedName).tag(placement)
                    }
                }
                .pickerStyle(.segmented)

                Picker("prefs.appearance.cardScale", selection: $model.cardScale) {
                    ForEach(CardScale.allCases) { size in
                        Text(size.localizedName).tag(size)
                    }
                }
                .pickerStyle(.menu)

                Picker("prefs.appearance.cardFinish", selection: $model.cardFinish) {
                    ForEach(OrbitPreferences.CardFinish.allCases) { material in
                        Text(material.localizedName).tag(material)
                    }
                }
                .pickerStyle(.menu)
                SettingsNote("prefs.appearance.cardFinish.note")

                Picker("prefs.appearance.accentColor", selection: $model.usesSystemAccentColor) {
                    Text("prefs.appearance.accentColor.system").tag(true)
                    Text("prefs.appearance.accentColor.custom").tag(false)
                }
                .pickerStyle(.segmented)
                SettingsNote("prefs.appearance.accentColor.note")

                if !model.usesSystemAccentColor {
                    ColorPicker(
                        "prefs.appearance.accentColor.custom",
                        selection: $model.accentColor,
                        supportsOpacity: false
                    )
                }
            } header: {
                Text("prefs.group.appearance")
            }

            Section {
                AppearancePreview(
                    cardScale: model.cardScale,
                    cardFinish: model.cardFinish,
                    accentColor: accentColor
                )
            } header: {
                Text("prefs.appearance.preview")
            }
        }
        .formStyle(.grouped)
    }
}

/// 外观预览直接复用环形界面的 OrbitGlassCardView，和真实卡片共用同一套外观。
private struct AppearancePreview: View {
    let cardScale: CardScale
    let cardFinish: OrbitPreferences.CardFinish
    let accentColor: Color

    @Environment(\.colorScheme) private var colorScheme
    /// 微调滑块变化时由槽位页递增，用来重建共用玻璃卡片的预览。
    @AppStorage("charmstone.appearanceRevision") private var appearanceRevision = 0

    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                GlassCardPreview(
                    dimension: previewDimension,
                    tint: previewTint,
                    accent: NSColor(accentColor),
                    appearanceName: cardFinish.appearanceName
                )
                    .frame(width: previewDimension, height: previewDimension * 1.2)
                    .id("\(previewDimension)-\(appearanceRevision)-\(cardFinish.rawValue)")

                cardAccessories
            }
            .frame(width: stageSize.width, height: stageSize.height)

            VStack(alignment: .leading, spacing: 4) {
                Text("Orbstone")
                    .font(.headline)
                Text("\(cardScale.localizedName) · \(cardFinish.localizedName)")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 6)
    }

    /// 图标与名称留在正向屏幕空间，和环上 SwiftUI 图标层一致：卡片倾斜、图标不跟随。
    private var cardAccessories: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: previewIcon, height: previewIcon)
            Spacer(minLength: 0)
            Text("Orbstone")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(OrbitPalette.accent(on: colorScheme))
                .lineLimit(1)
        }
        .padding(.top, previewDimension * 0.16)
        .padding(.bottom, previewDimension * 0.1)
        .frame(width: previewDimension, height: previewDimension * 1.2)
    }

    /// 预览也走图标取色，底色才和真实卡片同源。
    private var previewTint: NSColor {
        let record = AppRecord(
            id: Bundle.main.bundleIdentifier ?? "app.orbstone.local",
            name: "Orbstone",
            icon: NSApp.applicationIconImage,
            bundleURL: Bundle.main.bundleURL,
            processIdentifier: getpid()
        )
        return OrbitIconPalette.tint(for: record)
    }

    private var previewRatio: CGFloat { 0.55 }
    private var previewDimension: CGFloat { cardScale.dimension * previewRatio }
    private var previewIcon: CGFloat { cardScale.iconDimension * previewRatio }

    /// 留出倾斜之后的外接矩形，卡片不会被裁掉。
    private var stageSize: CGSize {
        CGSize(width: previewDimension * 1.9, height: previewDimension * 1.7)
    }
}

/// 把同一张玻璃卡片放进 SwiftUI 设置页，选中态与对角倾角都能看到。
private struct GlassCardPreview: NSViewRepresentable {
    let dimension: CGFloat
    let tint: NSColor
    let accent: NSColor
    let appearanceName: NSAppearance.Name?

    func makeNSView(context: Context) -> OrbitGlassCardView {
        let frame = NSRect(x: 0, y: 0, width: dimension, height: dimension * 1.2)
        let view = OrbitGlassCardView(frame: frame, tint: tint, accent: accent)
        view.setSelected(true)
        view.pinAngle(-.pi / 4)
        return view
    }

    func updateNSView(_ nsView: OrbitGlassCardView, context: Context) {
        nsView.appearance = appearanceName.flatMap(NSAppearance.init(named:))
        nsView.setAccent(accent)
    }
}

private struct CheatSheetEntry: Identifiable {
    let systemImage: String
    let text: String

    var id: String { systemImage }
}

private struct SettingsHintRow: View {
    let systemImage: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(OrbitPalette.burgundy)
                .frame(width: 18)

            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.callout)
    }
}

// MARK: - Charmstone 配置

/// 设置项下方的备注，统一为次级色的 caption，避免每项重复排版代码。
private struct SettingsNote: View {
    let text: Text

    init(_ key: LocalizedStringKey) { text = Text(key) }
    init(verbatim: String) { text = Text(verbatim: verbatim) }

    var body: some View {
        text
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// 数值微调滑块：标题、当前值、滑块与备注依次排布。
private struct TuningSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    var unit: String = ""
    var note: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                Spacer()
                Text("\(value, specifier: "%.2f")\(unit)")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Slider(value: $value, in: range, step: step)
            if !note.isEmpty { SettingsNote(verbatim: note) }
        }
    }
}

/// 只保留实际接入运行逻辑的配置项。
private struct CharmstoneSettingsPane: View {
    @ObservedObject var model: SettingsModel
    let accentColor: Color
    @AppStorage(CharmstoneConfig.slotCountKey, store: OrbitPreferences.store) private var storedSlotCount = 8
    @AppStorage("charmstone.modifier.command") private var command = true
    @AppStorage("charmstone.modifier.option") private var option = true
    @AppStorage("charmstone.modifier.control") private var control = true
    @AppStorage("charmstone.modifier.shift") private var shift = true
    @AppStorage("charmstone.arrowKeysDisplays") private var arrowKeysDisplays = true
    @AppStorage(CharmstoneConfig.ijklDirectionsKey, store: OrbitPreferences.store) private var ijklDirections = false
    @AppStorage("charmstone.trackpadGesture") private var trackpadGesture = true
    @AppStorage("charmstone.restToOneTouches") private var restToOneTouches = 4
    @AppStorage("charmstone.hover") private var hover = true
    @AppStorage("charmstone.bringAllWindowsFront") private var bringAllWindowsFront = true
    @AppStorage("charmstone.cardTintSaturation") private var cardTintSaturation = 0.45
    @AppStorage("charmstone.cardTintSaturationCap") private var cardTintSaturationCap = 0.36
    @AppStorage("charmstone.cardTintBrightness") private var cardTintBrightness = 0.84
    @AppStorage("charmstone.cardTintBrightnessCap") private var cardTintBrightnessCap = 0.72
    @AppStorage("charmstone.cardInnerWhiteBlend") private var cardInnerWhiteBlend = 0.10
    @AppStorage("charmstone.cardInnerAlpha") private var cardInnerAlpha = 0.76
    @AppStorage("charmstone.cardMidAlpha") private var cardMidAlpha = 0.38
    @AppStorage("charmstone.cardGradientMidpoint") private var cardGradientMidpoint = 0.42
    @AppStorage("charmstone.cardGradientEnd") private var cardGradientEnd = 1.0
    @AppStorage("charmstone.cardHighlightAlpha") private var cardHighlightAlpha = 0.12
    @AppStorage("charmstone.cardHighlightEnd") private var cardHighlightEnd = 0.26
    @AppStorage("charmstone.restDwell") private var restDwell = 0.15
    @AppStorage("charmstone.radialEdgePadding") private var radialEdgePadding = 8.0
    @AppStorage("charmstone.appearanceRevision") private var appearanceRevision = 0
    @State private var ring: CharmstoneRing = .near
    @State private var refresh = 0

    private var slotCount: Int { CharmstoneConfig.normalizedSlotCount(storedSlotCount) }

    /// 卡片外观的所有旋钮合成一个可比较的值，任一变化就重建外观预览。
    private var appearanceSignature: [Double] {
        [
            cardTintSaturation, cardTintSaturationCap, cardTintBrightness, cardTintBrightnessCap,
            cardInnerWhiteBlend, cardInnerAlpha, cardMidAlpha, cardGradientMidpoint,
            cardGradientEnd, cardHighlightAlpha, cardHighlightEnd,
        ]
    }

    var body: some View {
        Form {
            Section("圆环等分数（四的倍数，横竖向保持卡片居中）") {
                Picker("等分数", selection: Binding(
                    get: { slotCount },
                    set: { count in
                        // 必须在 AppStorage 发布新数量之前完成两个环的槽位迁移。
                        CharmstoneConfig.setSlotCount(count)
                        storedSlotCount = CharmstoneConfig.slotCount
                        refresh += 1
                    }
                )) {
                    ForEach([4, 8, 12, 16, 20, 24, 28, 32], id: \.self) { count in
                        Text("\(count)").tag(count)
                    }
                }
                Text("当前 \(slotCount) 等分，每个象限 \(slotCount / 4) 张卡片")
                    .font(.caption)
                SettingsNote(verbatim: "调整等分数时保留上下左右的槽位，其余应用按原方向重新排列；新增槽位为空，缩减时移除放不下的槽位。")
            }

            Section("环形配置框（选择 App 或文件夹）") {
                Picker("环", selection: $ring) {
                    Text("近环").tag(CharmstoneRing.near)
                    Text("远环").tag(CharmstoneRing.far)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                CharmstoneRingEditor(
                    ring: ring,
                    slotCount: slotCount,
                    cardScale: model.cardScale,
                    cardFinish: model.cardFinish,
                    accentColor: accentColor,
                    appearanceRevision: appearanceRevision,
                    refresh: $refresh
                )
                SettingsNote(verbatim: "点击槽位选择应用或文件夹，拖拽卡片可调换位置，也可从 Finder 拖入；悬停点右上角 × 或右键可清空。")
            }

            Section("唤出修饰键组合") {
                Toggle("⌘ Command", isOn: $command)
                Toggle("⌥ Option", isOn: $option)
                Toggle("⌃ Control", isOn: $control)
                Toggle("⇧ Shift", isOn: $shift)
                Toggle("修饰键 + 方向键唤出", isOn: $arrowKeysDisplays)
                Toggle("prefs.trigger.ijklDirections", isOn: $ijklDirections)
                SettingsNote("prefs.trigger.ijklDirections.note")
            }

            Section("触控板触发手势（Rest-to-One）") {
                Toggle("多指静止后收成单指时唤出", isOn: $trackpadGesture)
                Picker("静止手指数", selection: $restToOneTouches) {
                    ForEach([2, 3, 4, 5], id: \.self) { count in
                        Text("\(count) 指").tag(count)
                    }
                }
                .disabled(!trackpadGesture)
                InputMonitoringStatusRow()
                Text("静放多指后只留一指唤出圆环。把光标移出卡片外侧切到远环，移回圆环内侧切回近环。抬起最后一指确认所选应用。")
                    .font(.caption)
            }
            .onChange(of: trackpadGesture) { _, _ in TrackpadGestureMonitor.shared.restart() }
            .onChange(of: restToOneTouches) { _, _ in TrackpadGestureMonitor.shared.restart() }
            .onChange(of: restDwell) { _, _ in TrackpadGestureMonitor.shared.restart() }

            Section("手势与交互微调") {
                TuningSlider(title: "静止时长", value: $restDwell, range: 0.05...0.50, step: 0.01, unit: " 秒",
                             note: "多指静止至少这么久才允许收成单指唤出，避免放指瞬间误触。")
                TuningSlider(title: "径向边界余量", value: $radialEdgePadding, range: 0...30, step: 2, unit: " pt",
                             note: "内外边界相对卡片边缘的外扩量，决定手指滑多远才切远环或切回近环。")
                Text("静止时长与径向边界余量在下一次唤出时生效。")
                    .font(.caption)
            }

            Section("卡片颜色与渐变") {
                TuningSlider(title: "饱和度系数", value: $cardTintSaturation, range: 0.15...0.80, step: 0.05,
                             note: "图标取色后乘的饱和度系数，越大颜色越浓。")
                TuningSlider(title: "饱和度上限", value: $cardTintSaturationCap, range: 0.15...0.70, step: 0.05,
                             note: "压住高饱和图标的亮色底板，避免过艳。")
                TuningSlider(title: "亮度系数", value: $cardTintBrightness, range: 0.50...1.20, step: 0.04,
                             note: "图标取色的亮度系数，影响底色明暗。")
                TuningSlider(title: "亮度上限", value: $cardTintBrightnessCap, range: 0.40...0.95, step: 0.05,
                             note: "底色亮度上限，保持卡片柔和。")
                TuningSlider(title: "内缘混白", value: $cardInnerWhiteBlend, range: 0...0.40, step: 0.02,
                             note: "靠圆心一侧掺白比例，越小颜色越浓。")
                TuningSlider(title: "内缘不透明度", value: $cardInnerAlpha, range: 0.20...1.0, step: 0.04,
                             note: "靠圆心一侧的着色浓度。")
                TuningSlider(title: "中段不透明度", value: $cardMidAlpha, range: 0...0.80, step: 0.04,
                             note: "渐变中点的着色浓度，决定过渡快慢。")
                TuningSlider(title: "渐变中点", value: $cardGradientMidpoint, range: 0.10...0.90, step: 0.02,
                             note: "色标中间位置（卡片高度比例），影响渐隐节奏。")
                TuningSlider(title: "渐变终点", value: $cardGradientEnd, range: 0.50...1.0, step: 0.02,
                             note: "完全透明的位置，1.0 为卡片外缘，也是范围上限。")
                TuningSlider(title: "柔光强度", value: $cardHighlightAlpha, range: 0...0.40, step: 0.02,
                             note: "内缘白色柔光的不透明度。")
                TuningSlider(title: "柔光范围", value: $cardHighlightEnd, range: 0.05...0.60, step: 0.02,
                             note: "柔光淡出的位置（卡片高度比例）。")
                Text("颜色取图标主色，从靠圆心的内缘向外渐隐。外观预览会随滑块刷新，圆环在下一次唤出时使用新值。")
                    .font(.caption)
            }
            .onChange(of: appearanceSignature) { _, _ in appearanceRevision += 1 }

            Section("行为") {
                Toggle("鼠标所在扇区高亮", isOn: $hover)
                SettingsNote(verbatim: "光标落在整屏任一扇区就高亮对应卡片，卡片内外的空白也有效。")
                Toggle("激活时置前所有窗口", isOn: $bringAllWindowsFront)
                SettingsNote(verbatim: "确认时抬起目标应用的全部窗口；关闭时只带出主窗口和键窗口。")
            }

        }
        .formStyle(.grouped)
    }
}

/// The editor fits the ring into its actual settings viewport. It retains the
/// runtime card proportions and radial orientation, while making enough room
/// between neighbouring cards that even a 32-slot ring remains editable.
struct SlotEditorGeometry: Hashable {
    let canvasWidth: CGFloat
    let canvasHeight: CGFloat
    let cardWidth: CGFloat
    let cardHeight: CGFloat
    let radius: CGFloat

    init(size: CGSize, slotCount: Int, preferredCardSize: CGSize, preferredRadius: CGFloat) {
        canvasWidth = max(0, size.width)
        canvasHeight = max(0, size.height)
        let halfStep = CGFloat.pi / CGFloat(CharmstoneConfig.normalizedSlotCount(slotCount))
        let heightRatio = preferredCardSize.height / max(1, preferredCardSize.width)
        // Project the two rotated cards onto the direction joining their centres.
        // Add a small physical gap rather than overlapping their touch targets.
        let minimumRadiusRatio = (cos(halfStep) + heightRatio * sin(halfStep) + 0.12) / (2 * sin(halfStep))
        let radiusRatio = max(preferredRadius / max(1, preferredCardSize.width), minimumRadiusRatio)
        let availableRadius = max(0, min(canvasWidth, canvasHeight) / 2 - 12)
        let outerCornerRatio = hypot(radiusRatio + heightRatio / 2, 0.5)
        cardWidth = min(preferredCardSize.width, availableRadius / outerCornerRatio)
        cardHeight = cardWidth * heightRatio
        radius = cardWidth * radiusRatio
    }

    var canvasSize: CGSize { CGSize(width: canvasWidth, height: canvasHeight) }
    var cardSize: CGSize { CGSize(width: cardWidth, height: cardHeight) }
    var hub: CGPoint { CGPoint(x: canvasWidth / 2, y: canvasHeight / 2) }

    func center(for slot: CharmstoneSlot) -> CGPoint {
        CGPoint(x: hub.x + cos(slot.angle) * radius, y: hub.y + sin(slot.angle) * radius)
    }

    func hitSize(rotation: Double) -> CGSize {
        CGSize(
            width: abs(cos(rotation)) * cardWidth + abs(sin(rotation)) * cardHeight,
            height: abs(sin(rotation)) * cardWidth + abs(cos(rotation)) * cardHeight
        )
    }

    /// 悬停清空按钮的直径，随卡片尺寸缩放，确保小卡片不溢出且大卡片易点击。
    var clearButtonSize: CGFloat {
        min(20, max(10, min(cardWidth, cardHeight) * 0.28))
    }

    /// 清空按钮相对卡片中心的偏移，落在旋转后卡片的外侧角内，避免遮挡相邻槽位或超出画布。
    func clearButtonOffset(rotation: Double) -> CGPoint {
        let buttonRadius = clearButtonSize / 2
        let margin = min(3, min(cardWidth, cardHeight) * 0.06)
        let localX = max(0, cardWidth / 2 - buttonRadius - margin)
        let localY = -max(0, cardHeight / 2 - buttonRadius - margin)
        return CGPoint(
            x: localX * cos(rotation) - localY * sin(rotation),
            y: localX * sin(rotation) + localY * cos(rotation)
        )
    }

    /// 根据画布坐标命中目标槽位：优先精确命中旋转后的卡片矩形，其次匹配就近卡片；落在中心或环外返回空以取消拖拽。
    func slotIndex(at point: CGPoint, slotCount: Int, rotationFollow: Double = 1.0) -> Int? {
        let normalized = CharmstoneConfig.normalizedSlotCount(slotCount)
        let halfWidth = cardWidth / 2
        let halfHeight = cardHeight / 2
        var nearestIndex: Int?
        var nearestDistance = CGFloat.greatestFiniteMagnitude

        for index in 0 ..< normalized {
            let slot = CharmstoneSlot(index: index, count: normalized)
            let slotCenter = center(for: slot)
            let dx = point.x - slotCenter.x
            let dy = point.y - slotCenter.y
            let rotation = (slot.angle + .pi / 2) * rotationFollow
            let localX = dx * cos(-rotation) - dy * sin(-rotation)
            let localY = dx * sin(-rotation) + dy * cos(-rotation)
            if abs(localX) <= halfWidth && abs(localY) <= halfHeight {
                return index
            }
            let distance = hypot(dx, dy)
            if distance < nearestDistance {
                nearestDistance = distance
                nearestIndex = index
            }
        }

        // 拖回中心光源区视为取消，避免误换槽位。
        let hubDistance = hypot(point.x - hub.x, point.y - hub.y)
        let cancelRadius = max(16, radius - max(cardWidth, cardHeight) * 0.75)
        if hubDistance < cancelRadius { return nil }

        let dropTolerance = max(cardWidth, cardHeight) * 0.65
        return nearestDistance <= dropTolerance ? nearestIndex : nil
    }
}

/// The editor reads exactly the same slot records as the actual summon ring.
private struct CharmstoneRingEditor: View {
    let ring: CharmstoneRing
    let slotCount: Int
    let cardScale: CardScale
    let cardFinish: OrbitPreferences.CardFinish
    let accentColor: Color
    let appearanceRevision: Int
    @Binding var refresh: Int

    var body: some View {
        // Observe edits and the explicit count in the same render as the migration.
        let _ = refresh
        let targets = (0 ..< slotCount).map { CharmstoneConfig.target(slot: $0, ring: ring) }
        let apps = CharmstoneConfig.fixedApps(ring: ring, targets: targets)
        CharmstoneRingEditorCanvas(
            ring: ring,
            apps: apps,
            cardScale: cardScale,
            cardFinish: cardFinish,
            accentColor: accentColor,
            appearanceRevision: appearanceRevision,
            refresh: $refresh
        )
        .id("\(ring.rawValue)-\(slotCount)")
        .frame(height: max(340, CGFloat(slotCount) * 16))
    }
}

/// Hover and drag state belongs here so moving the pointer doesn't reload App icons.
private struct CharmstoneRingEditorCanvas: View {
    static let coordinateSpaceName = "slotEditorCanvas"

    let ring: CharmstoneRing
    let apps: [AppRecord]
    let cardScale: CardScale
    let cardFinish: OrbitPreferences.CardFinish
    let accentColor: Color
    let appearanceRevision: Int
    @Binding var refresh: Int
    @State private var hoveredIndex: Int?
    @State private var dropIndex: Int?
    @State private var draggingIndex: Int?
    @State private var dragPoint: CGPoint?
    @State private var dragTargetIndex: Int?
    @Environment(\.colorScheme) private var colorScheme

    private var highlightedIndex: Int? { dropIndex ?? dragTargetIndex ?? hoveredIndex }
    private var previewScheme: ColorScheme {
        switch cardFinish {
        case .white: .light
        case .black: .dark
        case .system: colorScheme
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let layout = SlotEditorGeometry(
                size: proxy.size,
                slotCount: apps.count,
                preferredCardSize: CGSize(width: cardScale.dimension, height: cardScale.height),
                preferredRadius: OrbitPreferences.ringRadius(cardCount: apps.count)
            )
            if layout.cardWidth >= 12 {
                ZStack {
                    SlotEditorGlassLayer(
                        apps: apps,
                        layout: layout,
                        accent: NSColor(accentColor),
                        finish: cardFinish,
                        highlightedIndex: highlightedIndex
                    )
                    .frame(width: layout.canvasWidth, height: layout.canvasHeight)
                    .id(SlotEditorGlassIdentity(
                        appIDs: apps.map(\.id), layout: layout, finish: cardFinish.rawValue,
                        revision: appearanceRevision
                    ))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)

                    ForEach(Array(apps.enumerated()), id: \.offset) { index, app in
                        let slot = CharmstoneSlot(index: index, count: apps.count)
                        CharmstoneRingSlot(
                            slot: slot,
                            ring: ring,
                            app: app,
                            layout: layout,
                            isHovered: draggingIndex == nil && hoveredIndex == index,
                            isDragging: draggingIndex == index,
                            onHover: { inside in
                                if inside { hoveredIndex = index }
                                else if hoveredIndex == index { hoveredIndex = nil }
                            },
                            onDragChanged: { location in
                                draggingIndex = index
                                dragPoint = location
                                dragTargetIndex = layout.slotIndex(
                                    at: location,
                                    slotCount: apps.count,
                                    rotationFollow: OrbitPreferences.cardRotationFollow
                                )
                            },
                            onDragEnded: { location in
                                let finalTarget = layout.slotIndex(
                                    at: location,
                                    slotCount: apps.count,
                                    rotationFollow: OrbitPreferences.cardRotationFollow
                                )
                                draggingIndex = nil
                                dragPoint = nil
                                dragTargetIndex = nil
                                if let target = finalTarget, target != index,
                                   apps.count == CharmstoneConfig.slotCount {
                                    CharmstoneConfig.swapTargets(slot: index, with: target, ring: ring)
                                    refresh += 1
                                }
                            },
                            isDropTargeted: Binding(
                                get: { dropIndex == index },
                                set: { targeted in
                                    if targeted { dropIndex = index }
                                    else if dropIndex == index { dropIndex = nil }
                                }
                            ),
                            refresh: $refresh
                        )
                        .position(layout.center(for: slot))
                        .zIndex(draggingIndex == index ? 2 : (highlightedIndex == index ? 1 : 0))
                    }

                    // The same illuminated hub, without summon-specific Esc or drop actions.
                    OrbitCenterControl(
                        mode: .cancel,
                        selectionToken: nil,
                        isFileTargeted: .constant(false),
                        onCancel: {},
                        onConfirm: {},
                        onDrop: { _ in false },
                        showsCaption: false
                    )
                    .scaleEffect(layout.cardWidth / cardScale.dimension)
                    .frame(width: layout.cardWidth, height: layout.cardHeight)
                    .position(layout.hub)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)

                    if let index = highlightedIndex, apps.indices.contains(index) {
                        let app = apps[index]
                        Group {
                            if app.isEmptySlot { Text("prefs.slot.empty") }
                            else { Text(verbatim: app.name) }
                        }
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(colorScheme == .dark ? Color.white.opacity(0.72) : Color.black.opacity(0.60))
                        .lineLimit(1)
                        .frame(maxWidth: max(48, min(150, (layout.radius - layout.cardHeight / 2) * 1.5)))
                        .position(x: layout.hub.x, y: layout.hub.y + layout.cardWidth * 0.54)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }

                    if let dragging = draggingIndex, let point = dragPoint,
                       apps.indices.contains(dragging), !apps[dragging].isEmptySlot {
                        Image(nsImage: apps[dragging].icon)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: layout.cardWidth * 0.72, height: layout.cardWidth * 0.72)
                            .shadow(color: .black.opacity(0.32), radius: 8, y: 4)
                            .position(point)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                            .zIndex(10)
                    }
                }
                .coordinateSpace(name: Self.coordinateSpaceName)
                .environment(\.colorScheme, previewScheme)
                .frame(width: layout.canvasWidth, height: layout.canvasHeight)
            }
        }
    }
}

/// Native cards are rebuilt only when content, geometry or material changes.
/// Hover/drag feedback is a cheap edge-layer update, not a new glass surface.
private struct SlotEditorGlassIdentity: Hashable {
    let appIDs: [String]
    let layout: SlotEditorGeometry
    let finish: String
    let revision: Int
}

private struct SlotEditorGlassLayer: NSViewRepresentable {
    let apps: [AppRecord]
    let layout: SlotEditorGeometry
    let accent: NSColor
    let finish: OrbitPreferences.CardFinish
    let highlightedIndex: Int?

    func makeNSView(context: Context) -> OrbitGlassCardsLayer {
        let view = OrbitGlassCardsLayer(
            apps: apps,
            size: layout.canvasSize,
            cardSize: layout.cardSize,
            radius: layout.radius,
            angleAt: { CharmstoneSlot(index: $0, count: apps.count).angle },
            accent: accent,
            allowsEmptySelection: true
        )
        view.appearance = finish.appearanceName.flatMap(NSAppearance.init(named:))
        view.updateSelection(highlightedIndex)
        return view
    }

    func updateNSView(_ nsView: OrbitGlassCardsLayer, context: Context) {
        nsView.appearance = finish.appearanceName.flatMap(NSAppearance.init(named:))
        nsView.setAccent(accent)
        nsView.updateSelection(highlightedIndex)
    }
}

/// Align the invisible interaction shape with the native tilted card; the App
/// icon itself stays upright, just as it does in the popup.
private struct SlotEditorHitShape: Shape {
    let cardSize: CGSize
    let rotation: Double

    func path(in rect: CGRect) -> Path {
        let card = CGRect(x: -cardSize.width / 2, y: -cardSize.height / 2,
                          width: cardSize.width, height: cardSize.height)
        let transform = CGAffineTransform(translationX: rect.midX, y: rect.midY).rotated(by: rotation)
        return Path(roundedRect: card, cornerRadius: OrbitRadius.card(cardSize.width)).applying(transform)
    }
}

/// Transparent SwiftUI interaction and upright icon layer above the native glass.
private struct CharmstoneRingSlot: View {
    let slot: CharmstoneSlot
    let ring: CharmstoneRing
    let app: AppRecord
    let layout: SlotEditorGeometry
    let isHovered: Bool
    let isDragging: Bool
    let onHover: (Bool) -> Void
    let onDragChanged: (CGPoint) -> Void
    let onDragEnded: (CGPoint) -> Void
    @Binding var isDropTargeted: Bool
    @Binding var refresh: Int

    private var rotation: Double { (slot.angle + .pi / 2) * OrbitPreferences.cardRotationFollow }

    var body: some View {
        let hitSize = layout.hitSize(rotation: rotation)
        ZStack {
            ZStack {
                Color.clear
                if app.isEmptySlot {
                    Image(systemName: "plus")
                        .font(.system(size: layout.cardWidth * 0.32, weight: .medium))
                        .foregroundStyle(.secondary)
                } else {
                    Image(nsImage: app.icon)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: layout.cardWidth * 0.62, height: layout.cardWidth * 0.62)
                }
            }
            .opacity(isDragging ? 0.3 : 1)
            .frame(width: hitSize.width, height: hitSize.height)
            .contentShape(SlotEditorHitShape(cardSize: layout.cardSize, rotation: rotation))
            .onTapGesture(perform: chooseTarget)
            .gesture(
                DragGesture(
                    minimumDistance: 6,
                    coordinateSpace: .named(CharmstoneRingEditorCanvas.coordinateSpaceName)
                )
                .onChanged { value in onDragChanged(value.location) }
                .onEnded { value in onDragEnded(value.location) },
                including: app.isEmptySlot ? .none : .all
            )
            .help(app.isEmptySlot ? Text("prefs.slot.empty") : Text(verbatim: app.name))
            .accessibilityLabel(app.isEmptySlot ? Text("prefs.slot.empty") : Text(verbatim: app.name))
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("slot-\(ring.rawValue)-\(slot.index)")

            if !app.isEmptySlot && isHovered && !isDropTargeted && !isDragging {
                let badgeSize = layout.clearButtonSize
                let offset = layout.clearButtonOffset(rotation: rotation)
                Button {
                    setTarget(nil)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(Color.white, Color.black.opacity(0.62))
                        .frame(width: badgeSize, height: badgeSize)
                        .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(Text("prefs.slot.clear"))
                .accessibilityLabel(Text("prefs.slot.clear"))
                .accessibilityIdentifier("slot-clear-\(ring.rawValue)-\(slot.index)")
                .offset(x: offset.x, y: offset.y)
            }
        }
        .frame(width: hitSize.width, height: hitSize.height)
        .contentShape(SlotEditorHitShape(cardSize: layout.cardSize, rotation: rotation))
        .onHover(perform: onHover)
        .contextMenu {
            Button(action: chooseTarget) {
                Label("prefs.slot.chooseTarget", systemImage: "folder")
            }
            if !app.isEmptySlot {
                Button(role: .destructive) { setTarget(nil) } label: {
                    Label("prefs.slot.clear", systemImage: "xmark.circle")
                }
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            guard let provider = providers.first else { return false }
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url, let chosen = CharmstoneSlotTarget(url: url) else { return }
                DispatchQueue.main.async { setTarget(chosen) }
            }
            return true
        }
    }

    private func chooseTarget() {
        if let chosen = CharmstoneConfig.chooseTarget() { setTarget(chosen) }
    }

    private func setTarget(_ target: CharmstoneSlotTarget?) {
        // A Finder drop can complete asynchronously after the user changes the count.
        guard slot.count == CharmstoneConfig.slotCount else { return }
        CharmstoneConfig.setTarget(target, slot: slot.index, ring: ring)
        refresh += 1
    }
}
