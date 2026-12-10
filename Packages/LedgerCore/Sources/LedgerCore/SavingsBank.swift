import Foundation

// MARK: - 具体银行参考利率（储蓄计划细化，2026-10-22 官网调研快照）。
//
// 设计约束（AGENTS.md 铁律 + Arena 方案第七节）：
// - App 零网络，利率是打进安装包的静态参考数据；各行利率随央行政策调整，
//   版本更新时按 sourceNote 注明的官网入口重新调研并更新本表。
// - 来源分级如实标注：官网利率表原文 / 官方调整公告 / 公开报道口径 / 参考估算，
//   不得把报道值伪装成官网核验值（Arena 方案 7.4）。
// - UI 必须标注「参考利率，实际以银行执行为准」；不得当成实时数据展示。
// - 金额口径不变：利率一律 Int 基点（bp，1bp = 0.01%）。
//
// 调研轮次背景：2025-05-20 六大国有银行（工/建/农/中/交/邮储）与招商银行下调挂牌利率，
// 2025-05-21 中信、兴业、浦发等股份制银行跟进；截至 2026-10-22 未见新一轮调整。

/// 参考利率的来源类型：区分官网核验与公开报道，UI 据此如实标注。
public enum SavingsRateSourceKind: String, Sendable, Codable {
    /// 银行官方发布的利率调整公告（原文已核对）。
    case officialAnnouncement
    /// 银行官网利率表页面（原文已核对）。
    case officialPage
    /// 官网页面未能直读（如停留旧轮快照或动态加载），按公开报道口径。
    case publicReport
    /// 无单一官网可引的市场参考估算（如城商/农商行整体档）。
    case referenceEstimate

    public var displayName: String {
        switch self {
        case .officialAnnouncement: return "银行官方公告"
        case .officialPage: return "银行官网利率表"
        case .publicReport: return "公开报道口径"
        case .referenceEstimate: return "参考估算"
        }
    }
}

/// 具体银行的人民币个人存款挂牌利率（活期 + 整存整取六档）。
/// 用于替代旧版三档 BankTier（旧档保留兼容，见 SavingsPlan.tier）。
public enum SavingsBank: String, CaseIterable, Sendable, Codable {
    case icbc          // 工商银行
    case ccb           // 建设银行
    case abc           // 农业银行
    case boc           // 中国银行
    case bocomm        // 交通银行
    case psbc          // 邮储银行
    case cmb           // 招商银行
    case citic         // 中信银行
    case cib           // 兴业银行
    case spdb          // 浦发银行
    case cityRural     // 城商/农商行参考档（非具体银行）

    public var displayName: String {
        switch self {
        case .icbc: return "工商银行"
        case .ccb: return "建设银行"
        case .abc: return "农业银行"
        case .boc: return "中国银行"
        case .bocomm: return "交通银行"
        case .psbc: return "邮储银行"
        case .cmb: return "招商银行"
        case .citic: return "中信银行"
        case .cib: return "兴业银行"
        case .spdb: return "浦发银行"
        case .cityRural: return "其他银行参考档"
        }
    }

    /// 是否为某一具体银行（false = 汇总参考档，UI 提示不代表任何一家银行）。
    public var isSpecificBank: Bool { self != .cityRural }

    /// 活期年利率（bp）。
    public var demandRateBp: Int {
        switch self {
        case .icbc, .ccb, .abc, .boc, .bocomm, .psbc, .cmb,
             .citic, .cib, .spdb: return 5
        case .cityRural: return 10
        }
    }

    /// 各存期挂牌参考年利率（bp）。邮储 6 个月/1 年略高于其他大行是官网真实差异；
    /// 城商/农商参考档 5 年低于 3 年的倒挂如实保留（2026-10 调研实测）。
    public func rateBp(term: DepositTerm) -> Int {
        switch self {
        case .icbc, .ccb, .abc, .boc, .bocomm, .cmb:
            switch term {
            case .m3: return 65
            case .m6: return 85
            case .y1: return 95
            case .y2: return 105
            case .y3: return 125
            case .y5: return 130
            }
        case .psbc:
            switch term {
            case .m3: return 65
            case .m6: return 86
            case .y1: return 98
            case .y2: return 105
            case .y3: return 125
            case .y5: return 130
            }
        case .citic, .cib, .spdb:
            switch term {
            case .m3: return 70
            case .m6: return 95
            case .y1: return 115
            case .y2: return 120
            case .y3: return 130
            case .y5: return 135
            }
        case .cityRural:
            switch term {
            case .m3: return 90
            case .m6: return 110
            case .y1: return 130
            case .y2: return 145
            case .y3: return 175
            case .y5: return 160
            }
        }
    }

    /// 一行展示主要期限利率："1年 0.95% · 3年 1.25% · 5年 1.30%"（编辑页/详情页共用）。
    public var rateSummary: String {
        [DepositTerm.y1, .y3, .y5]
            .map { "\($0.displayName) \(SavingsMath.rateText(bp: rateBp(term: $0)))" }
            .joined(separator: " · ")
    }

    /// 利率生效日（展示文案；城市档为调研时点）。
    public var effectiveDateText: String {
        switch self {
        case .icbc, .ccb, .abc, .boc, .bocomm, .psbc, .cmb: return "2025-05-20"
        case .citic, .cib, .spdb: return "2025-05-21"
        case .cityRural: return "2026-10 调研"
        }
    }

    /// 来源类型（决定 UI 如何标注可信度）。
    public var sourceKind: SavingsRateSourceKind {
        switch self {
        case .icbc: return .officialPage
        case .ccb: return .officialPage
        case .abc: return .officialPage
        case .boc: return .officialPage
        case .bocomm: return .officialAnnouncement
        case .psbc: return .officialPage
        case .cmb: return .officialPage
        case .citic: return .officialAnnouncement
        case .cib: return .officialPage
        case .spdb: return .publicReport
        case .cityRural: return .referenceEstimate
        }
    }

    /// 来源说明（一行中文，含官网入口，供 UI 展示；App 不联网打开，仅文字提示）。
    public var sourceNote: String {
        switch self {
        case .icbc: return "icbc.com.cn 官网「人民币存款利率表」"
        case .ccb: return "ccb.com 官网挂牌利率页（表格动态加载，数值与同期国有大行公告核对）"
        case .abc: return "abchina.com 官网「本外币利率」，标注自 2025-05-20 起执行"
        case .boc: return "boc.cn 官网《人民币存款利率表 2025-05-20》"
        case .bocomm: return "bankcomm.com 官方《关于调整人民币存款挂牌利率的公告》"
        case .psbc: return "psbc.com 官网「人民币利率查询」"
        case .cmb: return "cmbchina.com 官网储蓄存款利率表，标注自 2025-05-20 起执行"
        case .citic: return "中信银行官方《关于调整人民币存款挂牌利率的公告》（2025-05-21，居民存款档）"
        case .cib: return "cib.com.cn 官网存款利率页，标注自 2025-05-21 起执行"
        case .spdb: return "官网利率页未更新到最新轮次，按 2025-05-21 股份行集体调整的公开报道口径"
        case .cityRural: return "无单一官网可引，城商行/农商行常见利率区间的调研参考值，不代表任何一家银行"
        }
    }
}
