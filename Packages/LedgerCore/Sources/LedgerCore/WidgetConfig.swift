import Foundation

// MARK: - 小组件配置（主 App 设置页写入，小组件读取）

/// 每个尺寸的格式。A/B/C 版式语义见 WidgetViews.swift 根分发注释
/// （小：本周花费 / 预算圆环 / 区间收支；中：本周账周 / 可花+今日明细；大：月历账本 / 预算仪表盘。
/// 目前仅小尺寸有 C；中/大选 C 时回退各自 B 版式）。
public enum WidgetFormat: String, Codable, Sendable, CaseIterable {
    case a
    case b
    case c
}

public struct WidgetConfig: Codable, Sendable, Equatable {
    public var formatSmall: WidgetFormat
    public var formatMedium: WidgetFormat
    public var formatLarge: WidgetFormat
    /// true = 小组件上所有金额显示 ¥•••（用户决策：默认明码，开关可遮）。
    public var privacyMask: Bool
    /// 小组件外观主题 = 主 App 当前主题的 rawValue（"clean"/"parchment"/"nightBrown"）。
    /// 主题存在主 App 的 @AppStorage，组件进程读不到，须经此字段经 App Group 传递；
    /// 由 App 层在写配置/刷新快照时同步（WidgetSnapshotWriter.syncConfigTheme）。
    /// 自定义解码兼容旧配置（无该键 → "clean"）。
    public var theme: String

    public init(formatSmall: WidgetFormat = .a,
                formatMedium: WidgetFormat = .a,
                formatLarge: WidgetFormat = .a,
                privacyMask: Bool = false,
                theme: String = "clean") {
        self.formatSmall = formatSmall
        self.formatMedium = formatMedium
        self.formatLarge = formatLarge
        self.privacyMask = privacyMask
        self.theme = theme
    }

    public static let `default` = WidgetConfig()
}

extension WidgetConfig {
    /// 手写解码：旧版本 JSON 缺 theme 键时不让解码失败（decodeIfPresent → 默认清爽白）。
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        formatSmall = try container.decodeIfPresent(WidgetFormat.self, forKey: .formatSmall) ?? .a
        formatMedium = try container.decodeIfPresent(WidgetFormat.self, forKey: .formatMedium) ?? .a
        formatLarge = try container.decodeIfPresent(WidgetFormat.self, forKey: .formatLarge) ?? .a
        privacyMask = try container.decodeIfPresent(Bool.self, forKey: .privacyMask) ?? false
        theme = try container.decodeIfPresent(String.self, forKey: .theme) ?? "clean"
    }
}

/// 配置与快照在 App Group 里的读写（两端共用同一段代码，保证键名/编码一致）。
/// App Group 容器不存在时（如 LedgerCore 纯单测环境）全部静默降级：load 返回默认值、write 返回 false。
public enum WidgetConfigStore {

    public static let appGroupID = "group.com.liangshu.ledger"
    static let configKey = "widgetConfig.v1"

    /// 注入 suite 便于单测；生产路径走 App Group。
    public static func load(suite: UserDefaults? = UserDefaults(suiteName: appGroupID)) -> WidgetConfig {
        guard let suite,
              let raw = suite.string(forKey: configKey),
              let data = raw.data(using: .utf8),
              let config = try? JSONDecoder().decode(WidgetConfig.self, from: data) else {
            return .default
        }
        return config
    }

    public static func save(_ config: WidgetConfig, suite: UserDefaults? = UserDefaults(suiteName: appGroupID)) {
        guard let suite,
              let data = try? JSONEncoder().encode(config),
              let raw = String(data: data, encoding: .utf8) else { return }
        suite.set(raw, forKey: configKey)
    }
}

// MARK: - 深链（小组件 → 主 App；scheme 在主 App Info.plist 注册）

public enum WidgetDeepLink {
    public static let scheme = "ledger"
    public static var home: URL? { URL(string: "ledger://home") }
    public static var add: URL? { URL(string: "ledger://add") }
    public static var transactions: URL? { URL(string: "ledger://transactions") }
}

public enum WidgetSnapshotStore {

    public static let fileName = "widget-snapshot.json"

    /// App Group 容器根目录（不存在时 nil——无签名环境/纯单测）。
    public static func containerURL() -> URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: WidgetConfigStore.appGroupID)
    }

    public static func fileURL() -> URL? {
        containerURL()?.appendingPathComponent(fileName)
    }

    /// 原子写入 + 「首次解锁后可读」保护：重启后未解锁前小组件也能读到（Data Protection 铁律的平衡点，
    /// 文件内容只有聚合数字，无 OCR/备注）。文件保护选项仅 iOS 有（macOS 上跑 LedgerCore 单测时走纯原子写）。
    @discardableResult
    public static func write(_ snapshot: WidgetSnapshot) -> Bool {
        guard let container = containerURL(), let url = fileURL() else { return false }
        // 模拟器/首次使用时系统可能还没建容器目录，不建则原子写失败
        try? FileManager.default.createDirectory(at: container, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(snapshot) else { return false }
        var options: Data.WritingOptions = [.atomic]
        #if os(iOS)
        options.insert(.completeFileProtectionUntilFirstUserAuthentication)
        #endif
        do {
            try data.write(to: url, options: options)
            return true
        } catch {
            #if DEBUG
            // 仅诊断：文件系统错误信息本身不含金额；定位后移除
            print("[WidgetSnapshotStore] write failed:", error, "url:", url.path)
            #endif
            return false
        }
    }

    public static func load() -> WidgetSnapshot? {
        guard let url = fileURL(), let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(WidgetSnapshot.self, from: data)
    }
}
