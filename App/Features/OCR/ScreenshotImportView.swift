import SwiftUI
import SwiftData
import PhotosUI
import LedgerCore

/// Flow A 主路径（discovery §4）：PhotosPicker 过滤「屏幕截图」相簿，零相册权限。
struct ScreenshotSheet: View {
    var onFinished: () -> Void = {}

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScreenshotImportView(onFinished: { dismiss(); onFinished() })
                .navigationTitle("截图记账")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("取消") { dismiss(); onFinished() }
                    }
                }
        }
    }
}

struct ScreenshotImportView: View {
    var onFinished: () -> Void

    @State private var pickerItem: PhotosPickerItem?
    @State private var isProcessing = false
    @State private var stageText = ""
    @State private var parsed: PaymentResult?
    @State private var imageData: Data?
    @State private var showConfirmation = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: DS.s5) {
            if isProcessing {
                Spacer()
                ProgressView()
                    .controlSize(.large)
                Text(stageText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
            } else {
                Spacer()
                Image(systemName: "doc.text.viewfinder")
                    .font(.system(size: 48))
                    .foregroundStyle(.tertiary)
                VStack(spacing: DS.s1) {
                    Text("选择支付成功的截图")
                        .font(.title3.weight(.semibold))
                    Text("微信 / 支付宝付款后截一张图，金额、商户、分类自动识别")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                PhotosPicker(selection: $pickerItem, matching: .screenshots) {
                    Label("选择截图", systemImage: "photo.on.rectangle")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                Text("截图只在识别瞬间存在于内存，识别后立即释放")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                Spacer()
            }
        }
        .padding(DS.s6)
        .background { ThemePageBackground() }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task { await handle(item) }
        }
        .sheet(isPresented: $showConfirmation) {
            if let parsed {
                ConfirmationView(result: parsed, imageData: imageData, onFinished: onFinished)
            }
        }
        .alert("识别失败", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } })) {
            Button("好的", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func handle(_ item: PhotosPickerItem) async {
        isProcessing = true
        defer { isProcessing = false }
        do {
            stageText = "读取图片…"
            guard let data = try await item.loadTransferable(type: Data.self) else {
                throw VisionService.VisionError(message: "没有在这张截图中找到明确的支付金额。")
            }
            stageText = "识别文字…"
            let result = try await Task.detached(priority: .userInitiated) {
                try PaymentPipeline.process(data: data)
            }.value

            imageData = data
            parsed = result
            if result.amountCents != nil {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            }
            showConfirmation = true
        } catch {
            // VisionError 的文案已是用户可读中文（spec §45）；其余错误用通用兜底文案。
            errorMessage = (error as? VisionService.VisionError)?.message
                ?? "没有识别出支付金额。可以重试，或改用手动记账。"
        }
        pickerItem = nil
    }
}
