//
//  CharmstoneConfig.swift
//  Orbit
//
//  Charmstone 式固定槽位启动器的配置与数据源。
//

import AppKit
import Foundation
import UniformTypeIdentifiers

/// 唤出后可用的四个方向键。
nonisolated enum CharmstoneArrow: String {
    case up
    case right
    case down
    case left

    static func direction(for keyCode: Int64, ijklEnabled: Bool) -> Self? {
        switch keyCode {
        case 126: .up
        case 124: .right
        case 125: .down
        case 123: .left
        case 34 where ijklEnabled: .up     // I
        case 37 where ijklEnabled: .right  // L
        case 40 where ijklEnabled: .down   // K
        case 38 where ijklEnabled: .left   // J
        default: nil
        }
    }

    /// 四正方向在环上的象限序号。
    var quarter: Int {
        switch self {
        case .up: 0
        case .right: 1
        case .down: 2
        case .left: 3
        }
    }

    /// 方向键在屏幕坐标里的单位向量，y 向下为正，来源为键码对应的物理方向。
    var screenVector: (x: Double, y: Double) {
        switch self {
        case .up: (0, -1)
        case .right: (1, 0)
        case .down: (0, 1)
        case .left: (-1, 0)
        }
    }

    /// 是否沿环的竖直切线方向，用于判断当前位置的哪一组方向键负责换图标。
    var isVertical: Bool { self == .up || self == .down }
}

/// 近环与远环两套固定配置。
nonisolated enum CharmstoneRing: String, Hashable {
    case near
    case far
}

nonisolated enum CharmstoneSlotTarget: Equatable {
    case app(String)
    case folder(URL)

    var location: String {
        switch self {
        case .app(let identifier): return identifier
        case .folder(let url): return url.path
        }
    }

    init?(url: URL) {
        guard url.isFileURL else { return nil }
        let resolved = url.standardizedFileURL.resolvingSymlinksInPath()
        if resolved.pathExtension.lowercased() == "app",
           let identifier = Bundle(url: resolved)?.bundleIdentifier {
            self = .app(identifier)
        } else if Self.isFolder(resolved) {
            self = .folder(resolved)
        } else {
            return nil
        }
    }

    static func isFolder(_ url: URL) -> Bool {
        guard url.isFileURL,
              let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]) else { return false }
        return values.isDirectory == true && values.isPackage != true
    }
}

/// 圆环上的一个槽位，等分数可配置且始终为四的倍数。
nonisolated struct CharmstoneSlot: Identifiable, Equatable {
    let index: Int
    let count: Int

    var id: Int { index }

    /// 0 是 12 点方向，顺时针增长；四正方向始终落在卡片中心。
    var angle: Double {
        -Double.pi / 2 + 2 * Double.pi * Double(index) / Double(count)
    }

}

/// 配置读写与固定卡片数据源。
nonisolated enum CharmstoneConfig {
    private static let defaults = UserDefaults.standard

    private static func bool(_ key: String, fallback: Bool) -> Bool {
        guard let stored = defaults.object(forKey: "charmstone." + key) as? Bool else { return fallback }
        return stored
    }

    private static func integer(_ key: String, fallback: Int) -> Int {
        guard defaults.object(forKey: "charmstone." + key) != nil else { return fallback }
        return defaults.integer(forKey: "charmstone." + key)
    }

    /// 微调滑块的取值范围统一在读取处夹紧，避免手工改偏好文件把界面画崩。
    private static func double(_ key: String, fallback: Double, in range: ClosedRange<Double>) -> Double {
        guard defaults.object(forKey: "charmstone." + key) != nil else { return fallback }
        let stored = defaults.double(forKey: "charmstone." + key)
        return min(max(stored, range.lowerBound), range.upperBound)
    }

    // MARK: - 卡片颜色与渐变

    /// 图标取色后再乘的饱和度系数，来源是设置页「饱和度系数」滑块。
    static var cardTintSaturation: Double { double("cardTintSaturation", fallback: 0.45, in: 0.15...0.80) }
    /// 饱和度上限，压住高饱和图标的亮色底板。
    static var cardTintSaturationCap: Double { double("cardTintSaturationCap", fallback: 0.36, in: 0.15...0.70) }
    /// 图标取色的亮度系数与上限，来源是「亮度系数」「亮度上限」滑块。
    static var cardTintBrightness: Double { double("cardTintBrightness", fallback: 0.84, in: 0.50...1.20) }
    static var cardTintBrightnessCap: Double { double("cardTintBrightnessCap", fallback: 0.72, in: 0.40...0.95) }
    /// 内缘底色掺白比例，越小颜色越浓。
    static var cardInnerWhiteBlend: Double { double("cardInnerWhiteBlend", fallback: 0.10, in: 0...0.40) }
    /// 内缘与中段色标的 alpha，来源是「内缘不透明度」「中段不透明度」滑块。
    static var cardInnerAlpha: Double { double("cardInnerAlpha", fallback: 0.76, in: 0.20...1.0) }
    static var cardMidAlpha: Double { double("cardMidAlpha", fallback: 0.38, in: 0...0.80) }
    /// 渐变中点与完全透明点（卡片高度的比例）。
    static var cardGradientMidpoint: Double { double("cardGradientMidpoint", fallback: 0.42, in: 0.10...0.90) }
    static var cardGradientEnd: Double { double("cardGradientEnd", fallback: 1.0, in: 0.50...1.0) }
    /// 内缘白色柔光的强度与淡出位置。
    static var cardHighlightAlpha: Double { double("cardHighlightAlpha", fallback: 0.12, in: 0...0.40) }
    static var cardHighlightEnd: Double { double("cardHighlightEnd", fallback: 0.26, in: 0.05...0.60) }

    // MARK: - 手势与交互

    /// Rest-to-One 静止时长（秒），来源是设置页「静止时长」滑块。
    static var restDwell: TimeInterval { double("restDwell", fallback: 0.15, in: 0.05...0.50) }
    /// 径向换环内外边界相对卡片边缘的余量（点）。
    static var radialEdgePadding: CGFloat { CGFloat(double("radialEdgePadding", fallback: 8, in: 0...30)) }

    /// 圆环等分数，四的倍数保证横向竖向都有卡片居中。
    static let slotCountKey = "charmstone.slotCount"

    static func normalizedSlotCount(_ count: Int) -> Int {
        max(4, min(32, (count / 4) * 4))
    }

    @MainActor
    static var slotCount: Int {
        let store = OrbitPreferences.store
        let stored = store.object(forKey: slotCountKey) as? Int ?? 8
        return normalizedSlotCount(stored)
    }

    @MainActor
    static func setSlotCount(_ count: Int) {
        let oldCount = slotCount
        let newCount = normalizedSlotCount(count)
        guard oldCount != newCount else { return }

        // 先读出两个环的完整旧布局（包括默认值及显式空槽），再写入新布局。
        // 下标在新旧圆环上对应的角度不同，不能直接截断或追加原数组。
        let store = OrbitPreferences.store
        for ring in [CharmstoneRing.near, .far] {
            let oldTargets = (0 ..< oldCount).map { target(slot: $0, ring: ring) }
            let newTargets = resizedTargets(oldTargets, to: newCount)
            for (index, target) in newTargets.enumerated() {
                setTarget(target, slot: index, ring: ring)
            }
            if newCount < oldCount {
                for index in newCount ..< oldCount {
                    store.removeObject(forKey: slotKey(ring, index: index))
                }
            }
        }
        // 最后发布新数量，使读取方看到的都是已经迁移完的布局。
        store.set(newCount, forKey: slotCountKey)
    }

    /// 四正方向的目标（含空槽）固定，象限内按原角度尽可能保留已配置目标。
    /// 先最大化保留数，再最小化总角度偏移；匹配保持顺序，不跨象限、不重复填充。
    static func resizedTargets(_ old: [CharmstoneSlotTarget?], to count: Int) -> [CharmstoneSlotTarget?] {
        let newCount = normalizedSlotCount(count)
        guard old.count >= 4, old.count.isMultiple(of: 4) else {
            return Array(repeating: nil, count: newCount)
        }
        guard old.count != newCount else { return old }

        let oldQuarter = old.count / 4
        let newQuarter = newCount / 4
        var result = [CharmstoneSlotTarget?](repeating: nil, count: newCount)

        // Each quadrant has at most seven intermediate slots. An ordered matching
        // via dynamic programming finds the nearest layout even if some are empty.
        struct Plan {
            var pairs: [(source: Int, destination: Int)] = []
            var displacement = 0

            func isBetter(than other: Plan) -> Bool {
                if pairs.count != other.pairs.count { return pairs.count > other.pairs.count }
                return displacement < other.displacement
            }
        }

        for quarter in 0 ..< 4 {
            let oldStart = quarter * oldQuarter
            let newStart = quarter * newQuarter
            result[newStart] = old[oldStart]

            let sources = (1 ..< oldQuarter).filter { old[oldStart + $0] != nil }
            let destinations = Array(1 ..< newQuarter)
            guard !sources.isEmpty, !destinations.isEmpty else { continue }

            var plans = Array(
                repeating: Array(repeating: Plan(), count: destinations.count + 1),
                count: sources.count + 1
            )
            for i in sources.indices.reversed() {
                for j in destinations.indices.reversed() {
                    let source = sources[i]
                    let destination = destinations[j]
                    var best = plans[i + 1][j + 1]
                    best.pairs.insert((source, destination), at: 0)
                    // All angle differences share the same denominator, so integer
                    // distances avoid rounding-dependent choices at equal angles.
                    best.displacement += abs(source * newQuarter - destination * oldQuarter)
                    for alternative in [plans[i + 1][j], plans[i][j + 1]] {
                        if alternative.isBetter(than: best) { best = alternative }
                    }
                    plans[i][j] = best
                }
            }
            for pair in plans[0][0].pairs {
                result[newStart + pair.destination] = old[oldStart + pair.source]
            }
        }
        return result
    }

    @MainActor
    static var slots: [CharmstoneSlot] {
        let count = slotCount
        return (0 ..< count).map { CharmstoneSlot(index: $0, count: count) }
    }

    private static func slotKey(_ ring: CharmstoneRing, index: Int) -> String {
        let prefix = ring == .near ? "mainReticleSpec." : "farReticleSpec."
        return "charmstone." + prefix + String(index)
    }

    /// 默认应用按等分数循环取自用户已有的 Charmstone 主盘配置。
    private static let defaultBundleIDs = [
        "com.google.Chrome",
        "com.tencent.weterm",
        "com.todesktop.230313mzl4w4u92",
        "com.microsoft.VSCode",
        "com.tencent.WeWorkMac",
        "com.tinyapp.TablePlus",
        "com.postmanlabs.mac",
        "com.TickTick.task.mac",
    ]

    @MainActor
    static func target(slot index: Int, ring: CharmstoneRing) -> CharmstoneSlotTarget? {
        let stored = OrbitPreferences.store.object(forKey: slotKey(ring, index: index))
        switch stored {
        case let identifier as String:
            return identifier.isEmpty ? nil : .app(identifier)
        case let fields as [String: String]:
            guard let path = fields["folderPath"], path.hasPrefix("/") else { return nil }
            return .folder(URL(fileURLWithPath: path, isDirectory: true))
        default:
            return .app(defaultBundleIDs[index % defaultBundleIDs.count])
        }
    }

    @MainActor
    static func setTarget(_ target: CharmstoneSlotTarget?, slot index: Int, ring: CharmstoneRing) {
        let key = slotKey(ring, index: index)
        let store = OrbitPreferences.store
        switch target {
        case .app(let identifier):
            store.set(identifier, forKey: key)
        case .folder(let url):
            store.set(["folderPath": url.path], forKey: key)
        case nil:
            // 缺少键时使用默认 App，显式空字符串表示用户清空了该槽位。
            store.set("", forKey: key)
        }
    }

    /// 交换同一环中两个槽位的目标配置（目标为空槽时等价于移动并清空原槽）。
    @MainActor
    static func swapTargets(slot source: Int, with destination: Int, ring: CharmstoneRing) {
        let count = slotCount
        guard source != destination,
              (0 ..< count).contains(source),
              (0 ..< count).contains(destination) else { return }
        let sourceTarget = target(slot: source, ring: ring)
        let destinationTarget = target(slot: destination, ring: ring)
        setTarget(destinationTarget, slot: source, ring: ring)
        setTarget(sourceTarget, slot: destination, ring: ring)
    }

    /// 唤出修饰键组合，默认 Command+Option+Control+Shift。
    static var summonFlags: CGEventFlags {
        var flags: CGEventFlags = []
        if bool("modifier.command", fallback: true) { flags.insert(.maskCommand) }
        if bool("modifier.option", fallback: true) { flags.insert(.maskAlternate) }
        if bool("modifier.control", fallback: true) { flags.insert(.maskControl) }
        if bool("modifier.shift", fallback: true) { flags.insert(.maskShift) }
        return flags
    }

    /// 方向键唤出。
    static var arrowKeysDisplays: Bool { bool("arrowKeysDisplays", fallback: true) }

    static let ijklDirectionsKey = "charmstone.ijklDirections"
    static var ijklDirectionsEnabled: Bool { OrbitPreferences.store.bool(forKey: ijklDirectionsKey) }

    /// 触控板 Rest-to-One 手势开关，对应 Charmstone 的 trackpadGestureSelect。
    static var trackpadGestureEnabled: Bool { bool("trackpadGesture", fallback: true) }

    /// 静止手指数，默认四指，来源是 Charmstone 的 restToOneTouches。
    static var restToOneTouches: Int {
        max(2, min(5, integer("restToOneTouches", fallback: 4)))
    }

    /// 悬停高亮。
    static var hoverEnabled: Bool { bool("hover", fallback: true) }

    /// 激活时带到所有窗口前面。
    static var bringAllWindowsFront: Bool { bool("bringAllWindowsFront", fallback: true) }

    /// 按槽位顺序生成应用、文件夹和空卡片。
    @MainActor
    static func fixedApps(ring: CharmstoneRing, targets: [CharmstoneSlotTarget?]? = nil) -> [AppRecord] {
        let targets = targets ?? slots.map { target(slot: $0.index, ring: ring) }
        return targets.enumerated().map { index, target in
            switch target {
            case .app(let identifier):
                let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier)
                return AppRecord(
                    id: identifier + "#" + String(index),
                    name: url?.deletingPathExtension().lastPathComponent ?? identifier,
                    icon: icon(at: url, fallback: "app.fill"),
                    bundleURL: url,
                    processIdentifier: NSRunningApplication.runningApplications(withBundleIdentifier: identifier).first?.processIdentifier ?? 0,
                    bundleIdentifier: identifier
                )
            case .folder(let url):
                return AppRecord(
                    id: "\(ring.rawValue).folder#\(index)-\(url.hashValue)",
                    name: url.lastPathComponent,
                    icon: icon(at: url, fallback: "folder.fill"),
                    bundleURL: nil,
                    processIdentifier: 0,
                    folderURL: url
                )
            case nil:
                return AppRecord(
                    id: "\(ring.rawValue).empty#\(index)",
                    name: "",
                    icon: NSImage(),
                    bundleURL: nil,
                    processIdentifier: 0,
                    isEmptySlot: true
                )
            }
        }
    }

    @MainActor
    static func chooseTarget() -> CharmstoneSlotTarget? {
        let panel = NSOpenPanel()
        panel.message = NSLocalizedString("prefs.slot.chooseTarget", comment: "Slot chooser prompt")
        panel.allowedContentTypes = [.applicationBundle, .folder]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return CharmstoneSlotTarget(url: url)
    }

    @MainActor
    static func icon(for target: CharmstoneSlotTarget) -> NSImage {
        switch target {
        case .app(let identifier):
            return icon(at: NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier), fallback: "app.fill")
        case .folder(let url):
            return icon(at: url, fallback: "folder.fill")
        }
    }

    @MainActor
    private static func icon(at url: URL?, fallback: String) -> NSImage {
        if let url, FileManager.default.fileExists(atPath: url.path) {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        return NSImage(systemSymbolName: fallback, accessibilityDescription: nil) ?? NSImage()
    }
}
