import SwiftUI
import LedgerCore

/// 心情 → 系统语义色固定映射（T6 铁律：不自建品牌色、不进 theme.palette；
/// UIColor 语义色在浅色/深色及三主题下由系统自动适配）。
extension MoodType {
    var moodColor: Color {
        switch self {
        case .happy: return Color(uiColor: .systemGreen)
        case .calm: return Color(uiColor: .systemBlue)
        case .tired: return Color(uiColor: .systemOrange)
        case .irritable: return Color(uiColor: .systemRed)
        case .sad: return Color(uiColor: .systemIndigo)
        }
    }
}
