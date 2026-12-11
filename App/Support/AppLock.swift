import Foundation
import LocalAuthentication
import SwiftUI
import Observation

/// Face ID App Lock（discovery §12/13）。仅用于保护账本；生物数据由系统管理，本 App 永不接触。
@MainActor
@Observable
final class AppLockController {
    var isLocked = false
    var appLockEnabled: Bool {
        didSet { UserDefaults.standard.set(appLockEnabled, forKey: "appLockEnabled") }
    }

    init() {
        appLockEnabled = UserDefaults.standard.bool(forKey: "appLockEnabled")
        if appLockEnabled { isLocked = true } // 冷启动若开启锁则先锁
    }

    func scenePhaseChanged(_ phase: ScenePhase) {
        switch phase {
        case .background:
            if appLockEnabled { isLocked = true }
        case .inactive, .active:
            break
        @unknown default:
            break
        }
    }

    func unlock() async {
        guard appLockEnabled else {
            isLocked = false
            return
        }
        isLocked = !(await BiometricAuth.authenticate(reason: "解锁账本"))
    }

    /// 开启锁时校验一次生物识别可用性；成功才允许开启。
    func tryEnableLock() async -> Bool {
        guard await BiometricAuth.authenticate(reason: "开启 Face ID 保护账本") else { return false }
        appLockEnabled = true
        return true
    }

    /// C13（2026-12-11 交互审查）：关闭锁是安全降级，必须先验证机主——否则手机短暂离手
    /// （借人看照片）时任何人都可一键永久关锁。与开启对称：验证通过才允许关闭。
    func tryDisableLock() async -> Bool {
        guard await BiometricAuth.authenticate(reason: "验证后关闭 Face ID 锁") else { return false }
        appLockEnabled = false
        isLocked = false
        return true
    }
}

enum BiometricAuth {
    @MainActor
    static func authenticate(reason: String) async -> Bool {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            return false
        }
        return (try? await context.evaluatePolicy(
            .deviceOwnerAuthentication,
            localizedReason: reason)) ?? false
    }

    static var biometryAvailable: Bool {
        let context = LAContext()
        var error: NSError?
        return context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
    }
}

/// App Switcher 防窥遮罩（spec §46）：非前台时盖一层材质，快照不暴露财务数据。
/// 常开（不与锁开关绑定）[Engineering Decision]。首次激活前不遮，避免冷启动闪遮罩。
struct PrivacyCoverModifier: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    @State private var hasActivated = false

    func body(content: Content) -> some View {
        content.overlay {
            if hasActivated && scenePhase != .active {
                ZStack {
                    Rectangle().fill(.regularMaterial).ignoresSafeArea()
                    VStack(spacing: DS.s2) {
                        Image(systemName: "lock.shield")
                            .font(.system(size: 36))
                            .foregroundStyle(.tertiary)
                        Text("记账")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                    }
                }
                .transition(.opacity)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { hasActivated = true }
        }
    }
}

extension View {
    func privacyCover() -> some View { modifier(PrivacyCoverModifier()) }
}

struct LockScreenView: View {
    @Environment(AppLockController.self) private var appLock
    @State private var failed = false

    var body: some View {
        ZStack {
            Rectangle().fill(.background).ignoresSafeArea()
            VStack(spacing: DS.s4) {
                Spacer()
                Image(systemName: "faceid")
                    .font(.system(size: 52))
                    .foregroundStyle(.secondary)
                Text("账本已锁定")
                    .font(.title3.weight(.semibold))
                if failed {
                    Text("验证未通过，请重试")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("使用 Face ID 解锁") {
                    Task {
                        await appLock.unlock()
                        failed = appLock.isLocked
                    }
                }
                .buttonStyle(.borderedProminent)
                .padding(.bottom, DS.s8)
            }
        }
        .task { await appLock.unlock() }
        .interactiveDismissDisabled()
    }
}
