import SwiftUI

enum AppSurface {
    static var groupedBackground: Color {
        #if canImport(UIKit)
        Color(uiColor: .systemGroupedBackground)
        #else
        Color(nsColor: .windowBackgroundColor)
        #endif
    }

    static var cardBackground: Color {
        #if canImport(UIKit)
        Color(uiColor: .secondarySystemGroupedBackground)
        #else
        Color(nsColor: .controlBackgroundColor)
        #endif
    }

    static var tertiaryFill: Color {
        #if canImport(UIKit)
        Color(uiColor: .tertiarySystemFill)
        #else
        Color.secondary.opacity(0.12)
        #endif
    }
}

struct PolicySheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appTheme) private var theme

    private let fareTiers: [(String, String)] = [
        ("0–4 km", "3 元"),
        ("4–8 km", "4 元"),
        ("8–12 km", "5 元"),
        ("12–16 km", "6 元"),
        ("16–23 km", "7 元"),
        ("23–30 km", "8 元"),
        ("30–40 km", "9 元"),
        ("40–50 km", "10 元"),
        ("50 km 以上", "+1 元 / 15 km"),
    ]

    var body: some View {
        NavigationStack {
            List {
                Section("2026.12.01 最新分段里程票价") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                        ForEach(fareTiers, id: \.0) { tier in
                            VStack(spacing: 3) {
                                Text(tier.0)
                                    .font(theme.textFont(.caption2))
                                    .foregroundStyle(.secondary)
                                Text(tier.1)
                                    .font(theme.textFont(.subheadline, weight: .bold, monospacedDigits: true))
                                    .foregroundStyle(.primary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .themedInnerContainer(theme, cornerRadius: 3)
                        }
                    }
                    .padding(.vertical, 4)

                    Text("适用于全市常规轨道交通（1–18 号线及浦江线）；不含磁浮线、金山铁路、市域机场线及后续开通市域线。调价前旧规为 0–6 km 3 元、超 6 km 每 10 km 加 1 元。")
                        .font(theme.textFont(.footnote))
                        .foregroundStyle(.secondary)
                }

                Section("四档电子计次票（次卡）细则") {
                    ForEach(MetroPassTier.allCases) { tier in
                        HStack {
                            Label(tier.name, systemImage: "ticket.fill")
                                .foregroundStyle(tier.tintColor)
                                .font(theme.textFont(.body, weight: .semibold))
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text("¥\(Int(tier.price))")
                                    .font(theme.textFont(.headline, monospacedDigits: true))
                                Text("满用 ¥\(String(format: "%.2f", tier.fullUnitPrice)) / 次")
                                    .font(theme.textFont(.caption, monospacedDigits: true))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    policyRow(icon: "calendar.badge.clock", title: "有效期与激活", detail: "购票后 7 个自然日内手动激活，激活当日及之后 30 个自然日内有效（可跨自然月灵活启卡）。")
                    policyRow(icon: "arrow.triangle.branch", title: "不限乘距与虚拟换乘", detail: "适用范围内进出站扣 1 次；5 座虚拟换乘站（上海火车站、南京西路、虹桥2号航站楼、长清路、曹杨路）30 分钟内出站换乘仅扣 1 次。")
                    policyRow(icon: "arrow.uturn.backward.circle", title: "实名与退票", detail: "本人实名限持 1 份，用完可立即复购；有效期内未用完可退票，按已乘单程原价扣费后退差额（每自然年限退 3 次）。")
                }

                Section("满 90 元 9 折与公交换乘优惠") {
                    policyRow(icon: "percent", title: "自然月满 90 元 9 折（全渠道）", detail: "同一支付渠道（交通卡、银联卡、Metro大都会、随申码等）当月累计消费满 90 元后，超出 90 元部分自动享 9 折（取代原满 70 元 9 折）。")
                    policyRow(icon: "bus.fill", title: "120 分钟公交↔地铁换乘立减 1 元", detail: "持同一张上海交通卡或同一账号随申码，120 分钟内公交转地铁或地铁转公交后一段立减 1 元；公交→地铁→公交可连减 2 次共 2 元。")
                    policyRow(icon: "exclamationmark.triangle.fill", title: "优惠互斥提醒", detail: "地铁计次票不与满 90 元 9 折及公交换乘 1 元优惠同享（但可享 P+R 停车优惠）；高频公交接驳场景下常规刷卡往往更省钱。")
                    policyRow(icon: "sun.max.fill", title: "短期日票参考", detail: "同步调整为一日票 24 元（24 小时）、三日票 60 元（72 小时）。")
                }

                Section("完全离线与本机数据存储") {
                    policyRow(icon: "checkmark.shield.fill", title: "100% 离线运行 · 零网络请求", detail: "全网 19 条线路 415 座车站路网与 2026 票价/次卡算法均内置于应用本地，无网络环境或地铁隧道内均可秒开计算。")
                    policyRow(icon: "lock.doc.fill", title: "受保护的本机存储", detail: "通勤登记、公交换乘设定、收藏方案、近期查票与测算快照均以原子写入保存于本机沙盒，受系统数据保护。")
                    policyRow(icon: "externaldrive.fill", title: "单文件离线跨设备同步", detail: "支持一键覆盖导出 JSON 备份至「文件 → 我的 iPhone → 申通工具箱」，通过隔空投送（AirDrop）或「文件」App 导入即可在多台设备间完整同步。")
                }
            }
            #if os(iOS)
            .listStyle(.insetGrouped)
            #endif
            .scrollContentBackground(theme.isFlatChrome ? .hidden : .automatic)
            .themedPageBackground(theme)
            .navigationTitle("2026 官方票价与规则")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        AppHaptics.lightTap()
                        dismiss()
                    }
                }
            }
        }
    }

    private func policyRow(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.tint)
                .frame(width: 22)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(theme.textFont(.subheadline, weight: .semibold))
                Text(detail)
                    .font(theme.textFont(.footnote))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}
