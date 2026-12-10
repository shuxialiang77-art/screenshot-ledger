import SwiftUI
import LedgerCore

/// 首启：单屏说明（spec §43），无 Carousel；权限零预请求；快捷指令指引入口（PRD §6 首启行）。
struct WelcomeView: View {
    @AppStorage("hasOnboarded") private var hasOnboarded = false
    @Environment(\.modelContext) private var context

    var body: some View {
        NavigationStack {
            VStack(spacing: DS.s6) {
                Spacer()
                Image(systemName: "doc.text.viewfinder")
                    .font(.system(size: 56))
                    .foregroundStyle(.tint)
                    .padding(.bottom, DS.s2)
                Text("付款后截屏\n快速识别并记账")
                    .font(.title.weight(.bold))
                    .multilineTextAlignment(.center)

                VStack(alignment: .leading, spacing: DS.s4) {
                    step(index: 1, symbol: "camera.viewfinder",
                         text: "微信 / 支付宝付款成功后，截一张图")
                    step(index: 2, symbol: "wand.and.stars",
                         text: "自动识别金额、商户与分类")
                    step(index: 3, symbol: "checkmark.circle",
                         text: "确认一下，完成记账")
                }
                .padding(.horizontal, DS.s6)

                Spacer()
                Button {
                    hasOnboarded = true
                } label: {
                    Text("开始记账")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(.horizontal, DS.s6)

                #if DEBUG
                Button("填充演示数据（仅开发版）") {
                    DemoData.insertSampleData(context: context)
                    hasOnboarded = true
                }
                .font(.footnote)
                .padding(.bottom, DS.s2)
                #endif

                NavigationLink {
                    ShortcutGuideView()
                } label: {
                    Label("进阶：配置快捷指令，记账少点两下", systemImage: "arrow.triangle.branch")
                        .font(.footnote)
                }
                .padding(.bottom, DS.s5)
            }
            .padding(.top, DS.s8)
            .background { ThemePageBackground() }
        }
    }

    private func step(index: Int, symbol: String, text: String) -> some View {
        HStack(spacing: DS.s3) {
            ZStack {
                Circle().fill(Color.accentColor.opacity(0.12))
                Text("\(index)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
            }
            .frame(width: 24, height: 24)
            Image(systemName: symbol)
                .foregroundStyle(.tint)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.primary)
        }
    }
}
