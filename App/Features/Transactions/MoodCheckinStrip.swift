import SwiftUI
import SwiftData
import LedgerCore

/// 心情打卡条（T6 竞品图「每天打卡」）：选中某日时出现在日汇总卡下方的独立卡。
/// 点按 = 打卡（覆盖当天旧值）；再点当前已选 = 取消。失败（磁盘满等）弹中文提示，
/// 不做乐观显示——本地状态只在保存成功后才更新。
struct MoodCheckinStrip: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.modelContext) private var context
    /// 已 startOfDay 的选中日（与 DaySummaryCard 同口径）。
    let day: Date

    @State private var currentMood: MoodType?
    @State private var failureNotice: String?

    private var dayKey: String { MoodDayKey.key(for: day, calendar: .current) ?? "" }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.s2) {
            // B11（2026-12-11 交互审查）：补历史日的心情时问「今天」是时间语义混乱，跟随所选日
            Text(Calendar.current.isDateInToday(day) ? "今天心情如何？" : "\(TxnDisplay.dayTitle(for: day))心情如何？")
                .font(.caption2)
                .foregroundStyle(.secondary)
            HStack(spacing: DS.s2) {
                ForEach(MoodType.allCases, id: \.self) { mood in
                    moodButton(mood)
                }
            }
        }
        .padding(DS.s3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .themeCard(radius: DS.cornerS)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("mood.checkin")
        .onAppear(perform: reload)
        .onChange(of: day) { _, _ in reload() }
        .alert("没保存成功", isPresented: Binding(
            get: { failureNotice != nil },
            set: { if !$0 { failureNotice = nil } })) {
            Button("好的", role: .cancel) {}
        } message: {
            Text(failureNotice ?? "")
        }
    }

    private func reload() {
        currentMood = LedgerStore.MoodStore.record(forDay: dayKey, context: context)?.mood
    }

    private func moodButton(_ mood: MoodType) -> some View {
        let isSelected = currentMood == mood
        return Button {
            toggle(mood)
        } label: {
            VStack(spacing: DS.s1) {
                Image(systemName: mood.symbolName)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(isSelected ? Color.white : mood.moodColor)
                    .frame(width: 40, height: 40)
                    .background(isSelected ? mood.moodColor : mood.moodColor.opacity(0.14),
                                in: Circle())
                Text(mood.label)
                    .font(.caption2)
                    .foregroundStyle(isSelected ? mood.moodColor : Color.primary)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: currentMood)
        .accessibilityIdentifier("mood.checkin.\(mood.rawValue)")
        .accessibilityLabel("心情打卡：\(mood.label)")
        .accessibilityValue(isSelected ? "已选中" : "未选中")
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    private func toggle(_ mood: MoodType) {
        UISelectionFeedbackGenerator().selectionChanged()
        if currentMood == mood {
            LedgerStore.MoodStore.delete(dayKey: dayKey, context: context)
            currentMood = nil
        } else if LedgerStore.MoodStore.upsert(dayKey: dayKey, mood: mood, context: context) {
            currentMood = mood
        } else {
            failureNotice = "心情没有写进账本，请重试；若反复失败，请检查手机存储空间。"
        }
    }
}
