import Foundation
import LedgerCore

/// `ledger://` 深链（Stage 38 小组件点击回 App；未来快捷入口复用）。
/// 通知驱动：RootView.onOpenURL 解析 → 广播 → MainTabView 消费（切 Tab / 开随手记账）。
/// 锁屏遮罩照常覆盖整个界面——深链不会绕过 Face ID（验证通过后才看到路由结果）。
enum AppDeepLink: Equatable {
    case home
    /// 打开随手记账（ManualEntryView，含快速文字解析）。
    case add
    case transactions

    static func from(_ url: URL) -> AppDeepLink? {
        guard url.scheme == WidgetDeepLink.scheme else { return nil }
        switch url.host {
        case "add": return .add
        case "transactions": return .transactions
        default: return .home
        }
    }

    static let didReceiveNotification = Notification.Name("AppDeepLink.didReceive")

    static func post(_ link: AppDeepLink) {
        NotificationCenter.default.post(name: didReceiveNotification, object: nil,
                                        userInfo: ["link": link])
    }

    static func extract(from notification: Notification) -> AppDeepLink? {
        notification.userInfo?["link"] as? AppDeepLink
    }
}
