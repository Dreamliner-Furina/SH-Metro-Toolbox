import Charts
import SwiftUI

struct PassPlannerView: View {
    @Environment(CommuteStore.self) private var store
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    var initialFocusTier: MetroPassTier? = nil

    @State private var pickerTarget: PickerTarget?
    @State private var chartKind: ChartKind = .unitCost
    @State private var scrubbedRides: Int? = nil
    @State private var workdays: Int = 22
    @State private var extraRides: Int = 0
    @State private var showingWorkdayHelper = false
    @State private var showingSaveProfileAlert = false
    @State private var newProfileName = ""
    @State private var toastAt: Date?
    @State private var toastMessage = ""

    private enum PickerTarget: Identifiable {
        case origin
        case destination
        var id: Self { self }
    }

    private enum ChartKind: String, CaseIterable, Identifiable {
        case unitCost = "单次均价"
        case totalCost = "总成本对比"
        var id: Self { self }
    }

    private struct ChartDataPoint: Identifiable {
        let id: String
        let series: String
        let rides: Int
        let value: Double
    }

    private let ridePresets: [(String, Int)] = [
        ("20次", 20),
        ("30次", 30),
        ("44次·双休", 44),
        ("52次", 52),
        ("60次", 60),
        ("90次", 90),
    ]

    var body: some View {
        @Bindable var store = store
        let eval = store.evaluate()
        let hike = store.priceHikeComparison()

        VStack(spacing: 0) {
            if theme.isFlatChrome {
                FlatTopHeaderBar(title: "次卡测算与对比", showBack: true, onBack: { dismiss() }) {
                    NavigationLink {
                        BackupSyncView()
                    } label: {
                        Image(systemName: "externaldrive")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(.primary)
                            .frame(width: 36, height: 36)
                            .background(
                                theme.card,
                                in: RoundedRectangle(cornerRadius: 3, style: .continuous)
                            )
                            .overlay {
                                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                    .strokeBorder(theme.panelFrame, lineWidth: 1.05)
                            }
                    }
                    .buttonStyle(ThemedPressStyle())
                }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // 1. Hero Comparison Card: Buy Pass vs No Pass
                    verdictCard(eval: eval, hike: hike)

                    // 2. Commute Origin / Destination & Monthly Rides Registration
                    commuteRegistrationCard

                    // 3. Bus-Metro Transfer Registration (120-min -1 RMB)
                    busTransferCard(eval: eval)

                    // 4. Native Swift Charts Function Comparison (Unit Cost & Total Cost)
                    chartsCard

                    // 5. Complete 5-Plan Breakdown List (No Pass vs 4 Pass Tiers)
                    plansBreakdownCard(eval: eval)

                    // 6. Local Saved Commute Profiles, Monthly Snapshots & Offline Sync
                    savedRecordsAndSyncCard
                }
                .frame(maxWidth: 680)
                .padding(.horizontal, 16)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity)
            }
        }
        .themedPageBackground(theme)
        .navigationTitle("次卡测算与对比")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.large)
        .toolbar(theme.isFlatChrome ? .hidden : .visible, for: .navigationBar)
        #endif
        .toolbar {
            if theme.isApple {
                ToolbarItem(placement: .primaryAction) {
                    NavigationLink {
                        BackupSyncView()
                    } label: {
                        Label("备份与同步", systemImage: "externaldrive")
                    }
                }
            }
        }
        .alert("保存为常用通勤方案", isPresented: $showingSaveProfileAlert) {
            TextField("例如：工作日通勤、浦东驻场", text: $newProfileName)
            Button("保存") {
                store.saveCurrentProfile(named: newProfileName)
                AppHaptics.success()
                showToast("已保存至本机通勤方案")
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将当前起止站、月乘车次数与公交换乘配置保存到本机，随时一键切换并支持离线备份同步。")
        }
        .overlay(alignment: .bottom) {
            if toastAt != nil {
                Label(toastMessage, systemImage: "checkmark.circle.fill")
                    .font(theme.textFont(.footnote, weight: .semibold))
                    .themedToastBadge(theme)
                    .allowsHitTesting(false)
                    .padding(.bottom, 18)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: toastAt != nil)
        .task(id: toastAt) {
            guard let toastAt else { return }
            try? await Task.sleep(for: .seconds(2.2))
            if !Task.isCancelled && self.toastAt == toastAt {
                self.toastAt = nil
            }
        }
        .sheet(item: $pickerTarget) { target in
            ThemedScopeView { _ in
                StationPickerSheet(
                    title: target == .origin ? "选择通勤出发站" : "选择通勤目的站",
                    selectedStationID: target == .origin ? store.passOriginID : store.passDestID
                ) { selectedID in
                    if target == .origin {
                        store.passOriginID = selectedID
                    } else {
                        store.passDestID = selectedID
                    }
                    store.passFareOffset = 0
                }
            }
        }
    }

    // MARK: - 1. Hero Verdict & Non-Pass Comparison Card

    private func verdictCard(eval: CommuteEvaluationSummary, hike: PriceHikeComparison?) -> some View {
        let best = eval.bestPlan
        let regular = eval.regularPlan
        let isPassWinner = best.tier != nil

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Image(systemName: isPassWinner ? "ticket.fill" : "creditcard.fill")
                            .font(.caption.weight(.bold))
                        Text(isPassWinner ? "推荐购买次卡" : "建议不买次卡 · 直接刷卡")
                            .font(theme.textFont(.caption, weight: .semibold))
                    }
                    .foregroundStyle(best.tintColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(best.tintColor.opacity(0.14), in: Capsule())

                    Text(best.title)
                        .font(theme.textFont(.title2, weight: .bold))
                        .padding(.top, 2)

                    Text("\(store.passRouteTitle) · \(store.monthlyRides) 次/30天\(store.isBusActive ? " · 含公交接驳" : "")")
                        .font(theme.textFont(.footnote))
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 8)

                VStack(alignment: .trailing, spacing: 2) {
                    Text("¥\(String(format: "%.1f", best.total))")
                        .font(theme.textFont(.title, weight: .bold, monospacedDigits: true))
                        .foregroundStyle(best.tintColor)
                    Text("¥\(String(format: "%.2f", best.unitCost)) / \(eval.busActive ? "趟" : "次")")
                        .font(theme.textFont(.caption, monospacedDigits: true))
                        .foregroundStyle(.secondary)
                }
            }

            // Side-by-side: Optimal vs Not Buying Pass
            HStack(spacing: 10) {
                metricTile(
                    label: isPassWinner ? "买 \(best.shortTitle) 总花费" : "直接刷卡总花费",
                    value: "¥\(String(format: "%.1f", best.total))",
                    sub: eval.busActive
                        ? "地铁 ¥\(String(format: "%.0f", best.metroCost)) + 公交 ¥\(String(format: "%.0f", best.busCost))"
                        : "单均 ¥\(String(format: "%.2f", best.unitCost))",
                    tint: best.tintColor
                )

                metricTile(
                    label: isPassWinner ? "不买次卡总花费" : "最近次卡总花费",
                    value: isPassWinner
                        ? "¥\(String(format: "%.1f", regular.total))"
                        : "¥\(String(format: "%.1f", nearestPass(in: eval)?.total ?? regular.total))",
                    sub: isPassWinner
                        ? (eval.busActive
                            ? "含换乘省 ¥\(String(format: "%.1f", eval.regularBreakdown.transferSaved))"
                            : "满 90 元 9 折")
                        : "\(nearestPass(in: eval)?.shortTitle ?? "") 反而更贵",
                    tint: .primary
                )

                metricTile(
                    label: isPassWinner ? "买次卡每月省" : "不买卡每月省",
                    value: isPassWinner
                        ? "¥\(String(format: "%.1f", eval.savingsVsRegular))"
                        : "¥\(String(format: "%.1f", max(0, (nearestPass(in: eval)?.total ?? best.total) - best.total)))",
                    sub: isPassWinner
                        ? "年省约 ¥\(Int(round(eval.annualSavingsVsRegular)))"
                        : "换乘/9折更划算",
                    tint: isPassWinner ? .green : .blue
                )
            }

            if let hike {
                Divider()
                HStack(spacing: 10) {
                    Image(systemName: "chart.line.uptrend.xyaxis")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text("2026 调价前后对比")
                                .font(theme.textFont(.caption, weight: .semibold))
                            Spacer()
                            Text(hike.hedgedAmount > 0.1 ? "次卡对冲 \(hike.hedgePercent)% 涨幅" : "相比调价前 \(hike.netDelta >= 0 ? "+" : "")¥\(String(format: "%.1f", hike.netDelta))")
                                .font(theme.textFont(.caption2, weight: .semibold, monospacedDigits: true))
                                .foregroundStyle(hike.hedgedAmount > 0.1 ? .green : .secondary)
                        }
                        Text("调价前 ¥\(String(format: "%.1f", hike.oldTotal)) → 新规刷卡 ¥\(String(format: "%.1f", hike.newRegularTotal)) → 最优 ¥\(String(format: "%.1f", hike.newBestTotal))")
                            .font(theme.textFont(.caption, monospacedDigits: true))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(18)
        .themedCard(theme)
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(best.tintColor.opacity(0.22), lineWidth: 1)
        }
    }

    private func nearestPass(in eval: CommuteEvaluationSummary) -> PlanEvaluation? {
        eval.plans.filter { $0.tier != nil }.min(by: { $0.total < $1.total })
    }

    private func metricTile(label: String, value: String, sub: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(theme.textFont(.caption2))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(value)
                .font(theme.textFont(.headline, weight: .bold, monospacedDigits: true))
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(sub)
                .font(theme.textFont(.caption2, monospacedDigits: true))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.78)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(AppSurface.tertiaryFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - 2. Commute Route & Rides Registration Card

    private var commuteRegistrationCard: some View {
        @Bindable var store = store

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("登记通勤路线与频次", systemImage: "tram.fill")
                    .font(theme.textFont(.headline))
                Spacer()
                Picker("输入方式", selection: $store.passInputMode) {
                    ForEach(PassInputMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 176)
            }

            if store.passInputMode == .station {
                stationSelectorPair
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("平均单程原价")
                            .font(theme.textFont(.subheadline))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("¥\(CommuteStore.formatYuan(store.manualFare)) / 次")
                            .font(theme.textFont(.title3, weight: .bold, monospacedDigits: true))
                            .foregroundStyle(.tint)
                    }
                    Slider(value: $store.manualFare, in: 3...15, step: 0.5)
                        .onChange(of: store.manualFare) { _, _ in AppHaptics.selection() }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach([3.0, 4.0, 5.0, 6.0, 7.0, 8.0, 9.0, 10.0], id: \.self) { fare in
                                let selected = abs(store.manualFare - fare) < 0.01
                                Button("\(Int(fare))元") {
                                    AppHaptics.selection()
                                    store.manualFare = fare
                                }
                                .font(theme.textFont(.caption, weight: selected ? .bold : .medium))
                                .foregroundStyle(selected ? theme.onPrimary : .primary)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .background(selected ? theme.primary : theme.surfaceContainer, in: RoundedRectangle(cornerRadius: 3, style: .continuous))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                                        .strokeBorder(selected ? theme.panelFrame : theme.outlineVariant, lineWidth: 0.9)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }

            Divider()

            // Monthly rides control
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("30 天总乘坐次数")
                        .font(theme.textFont(.subheadline, weight: .medium))
                    Spacer()
                    Stepper(value: $store.monthlyRides, in: 1...150) {
                        Text("\(store.monthlyRides) 次")
                            .font(theme.textFont(.headline, weight: .bold, monospacedDigits: true))
                            .foregroundStyle(.tint)
                            .frame(minWidth: 56, alignment: .trailing)
                    }
                    .fixedSize()
                }

                Slider(
                    value: Binding(
                        get: { Double(min(120, store.monthlyRides)) },
                        set: { store.monthlyRides = Int($0.rounded()) }
                    ),
                    in: 1...120,
                    step: 1
                )

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(ridePresets, id: \.1) { item in
                            let selected = store.monthlyRides == item.1
                            Button(item.0) {
                                AppHaptics.selection()
                                withAnimation(.snappy(duration: 0.22)) {
                                    store.monthlyRides = item.1
                                }
                            }
                            .font(theme.textFont(.caption, weight: selected ? .bold : .medium))
                            .foregroundStyle(selected ? theme.onPrimary : .primary)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(selected ? theme.primary : theme.surfaceContainer, in: RoundedRectangle(cornerRadius: 3, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .strokeBorder(selected ? theme.panelFrame : theme.outlineVariant, lineWidth: 0.9)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                DisclosureGroup("按出勤工作日快速换算", isExpanded: $showingWorkdayHelper) {
                    VStack(spacing: 10) {
                        Stepper("出勤工作日：\(workdays) 天（× 2 次）", value: $workdays, in: 0...31)
                            .font(theme.textFont(.subheadline, monospacedDigits: true))
                        Stepper("周末/额外出行：\(extraRides) 次", value: $extraRides, in: 0...60)
                            .font(theme.textFont(.subheadline, monospacedDigits: true))
                        HStack {
                            Text("合计 \(max(1, workdays * 2 + extraRides)) 次 / 30 天")
                                .font(theme.textFont(.footnote, monospacedDigits: true))
                                .foregroundStyle(.secondary)
                            Spacer()
                            ThemedSmallPillButton(title: "应用次数") {
                                AppHaptics.primaryAction()
                                store.monthlyRides = max(1, workdays * 2 + extraRides)
                            }
                        }
                    }
                    .padding(.top, 8)
                }
                .font(theme.textFont(.footnote, weight: .medium))
                .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .themedCard(theme)
    }

    private var stationSelectorPair: some View {
        let originName = store.network.station(for: store.passOriginID)?.name ?? "选择出发站"
        let destName = store.network.station(for: store.passDestID)?.name ?? "选择目的站"
        let route = store.passRoute

        return VStack(spacing: 10) {
            HStack(spacing: 10) {
                VStack(spacing: 8) {
                    stationButton(dotColor: .green, label: "出发站", value: originName) {
                        AppHaptics.lightTap()
                        pickerTarget = .origin
                    }
                    stationButton(dotColor: .red, label: "目的站", value: destName) {
                        AppHaptics.lightTap()
                        pickerTarget = .destination
                    }
                }

                ThemedCircleIconButton(systemImage: "arrow.up.arrow.down", size: 38) {
                    AppHaptics.selection()
                    withAnimation(.snappy(duration: 0.24)) {
                        store.swapPassStations()
                    }
                }
                .accessibilityLabel("互换起终点")
            }

            if let route {
                HStack(spacing: 8) {
                    Text("单程 ¥\(Int(store.passEffectiveFare))")
                        .font(theme.textFont(.subheadline, weight: .bold, monospacedDigits: true))
                        .foregroundStyle(.tint)
                    Text("· 约 \(String(format: "%.1f", route.distanceKm)) km · \(route.stops) 站 · 换乘 \(route.transferCount) 次")
                        .font(theme.textFont(.caption, monospacedDigits: true))
                        .foregroundStyle(.secondary)
                    Spacer()
                    HStack(spacing: 5) {
                        ThemedCircleIconButton(systemImage: "minus", size: 26, disabled: store.passEffectiveFare <= 3) {
                            if store.passEffectiveFare > 3 {
                                AppHaptics.lightTap()
                                store.passFareOffset -= 1
                            }
                        }

                        ThemedCircleIconButton(systemImage: "plus", size: 26, disabled: store.passEffectiveFare >= 20) {
                            if store.passEffectiveFare < 20 {
                                AppHaptics.lightTap()
                                store.passFareOffset += 1
                            }
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .themedInnerContainer(theme)
            }
        }
    }

    private func stationButton(dotColor: Color, label: String, value: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 9, height: 9)
                Text(label)
                    .font(theme.textFont(.caption))
                    .foregroundStyle(.secondary)
                    .frame(width: 42, alignment: .leading)
                Text(value)
                    .font(theme.textFont(.body, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(AppSurface.tertiaryFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - 3. Bus-Metro Transfer Card

    private func busTransferCard(eval: CommuteEvaluationSummary) -> some View {
        @Bindable var store = store

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("公交换乘信息", systemImage: "bus.fill")
                    .font(theme.textFont(.headline))
                Spacer()
                if store.isBusActive {
                    Text("换乘省 ¥\(String(format: "%.1f", eval.regularBreakdown.transferSaved))/月")
                        .font(theme.textFont(.caption, weight: .semibold, monospacedDigits: true))
                        .foregroundStyle(.blue)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Color.blue.opacity(0.12), in: Capsule())
                } else {
                    Text("无公交接驳")
                        .font(theme.textFont(.caption))
                        .foregroundStyle(.secondary)
                }
            }

            Picker("公交换乘模式", selection: $store.busMode) {
                ForEach(BusTransferMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: store.busMode) { _, _ in AppHaptics.selection() }

            if store.busMode == .perTrip {
                HStack(spacing: 8) {
                    busScenarioTile(title: "仅单程", sub: "0.5次/趟", value: 0.5)
                    busScenarioTile(title: "单端往返", sub: "1次/趟", value: 1.0)
                    busScenarioTile(title: "两端全程", sub: "2次/趟", value: 2.0)
                }
            } else if store.busMode == .monthly {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("30 天公交换乘次数")
                            .font(theme.textFont(.subheadline))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Stepper(value: $store.busMonthlyCount, in: 0...200) {
                            Text("\(store.busMonthlyCount) 次")
                                .font(theme.textFont(.subheadline, weight: .bold, monospacedDigits: true))
                        }
                        .fixedSize()
                    }
                    Slider(
                        value: Binding(
                            get: { Double(min(150, store.busMonthlyCount)) },
                            set: { store.busMonthlyCount = Int($0.rounded()) }
                        ),
                        in: 0...150,
                        step: 1
                    )
                }
            }

            if store.busMode != .none {
                HStack {
                    Text("单次地面公交票价")
                        .font(theme.textFont(.subheadline))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker("公交票价", selection: $store.busFare) {
                        Text("1元").tag(1.0)
                        Text("2元").tag(2.0)
                        Text("3元").tag(3.0)
                        Text("4元").tag(4.0)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 196)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("120 分钟换乘立减 1 元（公交→地铁→公交可连减 2 次）：")
                        .font(theme.textFont(.caption, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text("• 不买次卡（交通卡/随申码）：享公交换乘优惠省 ¥\(String(format: "%.1f", eval.regularBreakdown.transferSaved))/月，并与满 90 元 9 折叠加。")
                        .font(theme.textFont(.caption, monospacedDigits: true))
                        .foregroundStyle(.secondary)
                    Text("• 买地铁次卡：不享公交换乘优惠，\(CommuteStore.formatYuan(eval.regularBreakdown.effectiveBusTransfers)) 次接驳公交需按全价 ¥\(String(format: "%.1f", eval.regularBreakdown.busRaw)) 另付。")
                        .font(theme.textFont(.caption, monospacedDigits: true))
                        .foregroundStyle(.orange)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AppSurface.tertiaryFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .padding(16)
        .themedCard(theme)
    }

    private func busScenarioTile(title: String, sub: String, value: Double) -> some View {
        let selected = abs(store.busPerTrip - value) < 0.01
        return Button {
            AppHaptics.selection()
            withAnimation(.snappy(duration: 0.2)) {
                store.busPerTrip = value
            }
        } label: {
            VStack(spacing: 3) {
                Text(title)
                    .font(theme.textFont(.caption, weight: .bold))
                Text(sub)
                    .font(theme.textFont(.caption2, monospacedDigits: true))
                    .opacity(0.85)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .foregroundStyle(selected ? .white : .primary)
            .background(selected ? Color.accentColor : AppSurface.tertiaryFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - 4. Swift Charts Function Curves (Unit Cost & Total Cost)

    private var chartsCard: some View {
        let xMax = max(100, min(120, store.monthlyRides))
        let fare = store.passEffectiveFare
        let points = buildChartSeries(xMax: xMax, fare: fare)
        let focusN = scrubbedRides ?? min(store.monthlyRides, xMax)
        let focusEval = store.evaluate(rides: focusN, fare: fare)

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("函数图像对比", systemImage: "chart.xyaxis.line")
                    .font(theme.textFont(.headline))
                Spacer()
                Picker("图表类型", selection: $chartKind) {
                    ForEach(ChartKind.allCases) { kind in
                        Text(kind.rawValue).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 170)
                .onChange(of: chartKind) { _, _ in AppHaptics.selection() }
            }

            // Live Scrub Readout Strip
            HStack(spacing: 8) {
                Text("\(focusN) 次/月")
                    .font(theme.textFont(.caption, weight: .bold, monospacedDigits: true))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.accentColor.opacity(0.14), in: Capsule())
                    .foregroundStyle(.tint)

                Text("最优：\(focusEval.bestPlan.shortTitle) ¥\(String(format: "%.1f", focusEval.bestPlan.total))（¥\(String(format: "%.2f", focusEval.bestPlan.unitCost))/次）")
                    .font(theme.textFont(.caption, monospacedDigits: true))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }

            Chart {
                ForEach(points) { pt in
                    LineMark(
                        x: .value("次数", pt.rides),
                        y: .value(chartKind == .unitCost ? "单次均价" : "总成本", pt.value)
                    )
                    .foregroundStyle(by: .value("方案", pt.series))
                    .lineStyle(StrokeStyle(lineWidth: pt.series == "常规" ? 2.5 : 2.0))
                }

                RuleMark(x: .value("当前次数", focusN))
                    .foregroundStyle(.secondary.opacity(0.65))
                    .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
            }
            .chartForegroundStyleScale([
                "常规": Color.blue,
                "35次卡": Color.orange,
                "45次卡": Color.green,
                "60次卡": Color.purple,
                "90次卡": Color.pink,
            ])
            .chartXScale(domain: 1...xMax)
            .chartYScale(domain: yDomain(for: fare, xMax: xMax))
            .chartXSelection(value: $scrubbedRides)
            .chartLegend(position: .bottom, alignment: .leading, spacing: 10)
            .frame(height: 240)

            Text("左右拖动图表可实时查看任意乘车次数下「不买次卡」与四档计次票的精确价格。")
                .font(theme.textFont(.caption2))
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .themedCard(theme)
    }

    private func buildChartSeries(xMax: Int, fare: Double) -> [ChartDataPoint] {
        var result: [ChartDataPoint] = []
        result.reserveCapacity(5 * (xMax / 2 + 10))
        // Sample densely including exact pass thresholds (35, 45, 60, 90) and current rides
        var ns = Set<Int>([1, 35, 45, 60, 90, xMax, min(store.monthlyRides, xMax)])
        for n in stride(from: 2, through: xMax, by: 2) { ns.insert(n) }
        let sortedNs = ns.filter { $0 >= 1 && $0 <= xMax }.sorted()

        for n in sortedNs {
            let regTot = store.regularBreakdown(rides: n, fare: fare).total
            let regVal = chartKind == .unitCost ? regTot / Double(n) : regTot
            result.append(ChartDataPoint(id: "reg-\(n)", series: "常规", rides: n, value: regVal))

            for tier in MetroPassTier.allCases {
                let tot = store.passCostBreakdown(tier: tier, rides: n, fare: fare).total
                let val = chartKind == .unitCost ? tot / Double(n) : tot
                // Clamp hyperbola extreme left values only for unitCost so chart scale remains clean
                let clamped = chartKind == .unitCost ? min(val, fare + (store.isBusActive ? 10 : 6)) : val
                result.append(ChartDataPoint(id: "\(tier.rawValue)-\(n)", series: tier.name, rides: n, value: clamped))
            }
        }
        return result
    }

    private func yDomain(for fare: Double, xMax: Int) -> ClosedRange<Double> {
        if chartKind == .unitCost {
            let sample = [35, 45, 60, min(90, xMax)]
            var minV = Double.infinity
            var maxV = 0.0
            for n in sample {
                let r = store.regularBreakdown(rides: n, fare: fare).total / Double(n)
                minV = min(minV, r)
                maxV = max(maxV, r)
                for tier in MetroPassTier.allCases {
                    let v = store.passCostBreakdown(tier: tier, rides: n, fare: fare).total / Double(n)
                    minV = min(minV, v)
                    maxV = max(maxV, v)
                }
            }
            let lo = max(0, floor(minV - 0.8))
            let hi = min(24, ceil(max(maxV + 2.0, lo + 5.0)))
            return lo...hi
        } else {
            var maxT = store.regularBreakdown(rides: xMax, fare: fare).total
            for tier in MetroPassTier.allCases {
                maxT = max(maxT, store.passCostBreakdown(tier: tier, rides: xMax, fare: fare).total)
            }
            let hi = max(250, ceil(maxT / 50.0) * 50.0)
            return 0...hi
        }
    }

    // MARK: - 5. 5-Plan Complete Comparison Card

    private func plansBreakdownCard(eval: CommuteEvaluationSummary) -> some View {
        @Bindable var store = store
        let sorted = eval.plans.sorted { $0.total < $1.total }
        let maxTotal = max(sorted.map(\.total).max() ?? 1, 1)

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("全方案花费明细", systemImage: "list.bullet.rectangle.portrait")
                    .font(theme.textFont(.headline))
                Spacer()
                Picker("超出次卡后", selection: $store.overflowStrategy) {
                    ForEach(OverflowStrategy.allCases) { strat in
                        Text(strat.rawValue).tag(strat)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 158)
                .onChange(of: store.overflowStrategy) { _, _ in AppHaptics.selection() }
            }

            VStack(spacing: 12) {
                ForEach(sorted) { plan in
                    let isWinner = plan.id == eval.bestPlan.id
                    let isFocused = initialFocusTier != nil && plan.tier == initialFocusTier
                    let diff = eval.regularPlan.total - plan.total

                    VStack(alignment: .leading, spacing: 7) {
                        HStack(alignment: .firstTextBaseline) {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(plan.tintColor)
                                    .frame(width: 9, height: 9)
                                Text(plan.title)
                                    .font(theme.textFont(.subheadline, weight: .semibold))
                                if isWinner {
                                    Text("最划算")
                                        .font(theme.textFont(.caption2, weight: .bold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(plan.tintColor, in: Capsule())
                                }
                            }

                            Spacer()

                            VStack(alignment: .trailing, spacing: 1) {
                                Text("¥\(String(format: "%.1f", plan.total))")
                                    .font(theme.textFont(.headline, weight: .bold, monospacedDigits: true))
                                    .foregroundStyle(isWinner ? plan.tintColor : .primary)
                                Text("¥\(String(format: "%.2f", plan.unitCost)) / \(eval.busActive ? "趟" : "次")")
                                    .font(theme.textFont(.caption2, monospacedDigits: true))
                                    .foregroundStyle(.secondary)
                            }
                        }

                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(AppSurface.tertiaryFill)
                                Capsule()
                                    .fill(plan.tintColor.opacity(isWinner ? 1.0 : 0.65))
                                    .frame(width: max(12, geo.size.width * CGFloat(plan.total / maxTotal)))
                                    .animation(.snappy(duration: 0.3), value: plan.total)
                            }
                        }
                        .frame(height: 7)

                        HStack {
                            Text(plan.detailNote)
                                .font(theme.textFont(.caption, monospacedDigits: true))
                                .foregroundStyle(.secondary)
                            Spacer(minLength: 8)
                            if plan.tier == nil {
                                Text("不买卡基准")
                                    .font(theme.textFont(.caption2, weight: .medium))
                                    .foregroundStyle(.secondary)
                            } else {
                                if diff > 0.05 {
                                    Text("比不买卡省 ¥\(String(format: "%.1f", diff))")
                                        .font(theme.textFont(.caption, weight: .semibold, monospacedDigits: true))
                                        .foregroundStyle(.green)
                                } else if diff < -0.05 {
                                    Text("贵 ¥\(String(format: "%.1f", -diff))")
                                        .font(theme.textFont(.caption, weight: .medium, monospacedDigits: true))
                                        .foregroundStyle(.red)
                                } else {
                                    Text("持平")
                                        .font(theme.textFont(.caption))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }

                        if let be = plan.breakEvenRides {
                            Text("当前条件下 ≥ \(be) 次起跑赢不买次卡")
                                .font(theme.textFont(.caption2, monospacedDigits: true))
                                .foregroundStyle(.secondary)
                        } else if plan.tier != nil {
                            Text("当前单价与换乘条件下该卡无法回本")
                                .font(theme.textFont(.caption2))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(12)
                    .background(
                        isWinner ? plan.tintColor.opacity(0.08) : (isFocused ? Color.accentColor.opacity(0.06) : AppSurface.tertiaryFill.opacity(0.55)),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                    )
                    .overlay {
                        if isWinner || isFocused {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(plan.tintColor.opacity(isWinner ? 0.35 : 0.22), lineWidth: 1)
                        }
                    }
                }
            }
        }
        .padding(16)
        .themedCard(theme)
    }

    // MARK: - 6. Local Saved Profiles, Snapshots & Cross-Device Offline Sync

    private var savedRecordsAndSyncCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("本机存储与收藏方案", systemImage: "bookmark.circle.fill")
                    .font(theme.textFont(.headline))
                Spacer()
                Text("完全离线")
                    .font(theme.textFont(.caption2, weight: .semibold))
                    .foregroundStyle(.green)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.green.opacity(0.14), in: Capsule())
            }

            // Quick local save actions
            HStack(spacing: 10) {
                Button {
                    AppHaptics.lightTap()
                    newProfileName = store.passRouteTitle
                    showingSaveProfileAlert = true
                } label: {
                    Label("保存为方案", systemImage: "bookmark.fill")
                        .font(theme.textFont(.subheadline, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(theme.card, in: RoundedRectangle(cornerRadius: 3, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .strokeBorder(theme.panelFrame, lineWidth: 1.1)
                        }
                }
                .buttonStyle(ThemedPressStyle())

                Button {
                    store.recordCurrentPassSnapshot()
                    AppHaptics.success()
                    showToast("已记入本机测算记录")
                } label: {
                    Label("记入测算记录", systemImage: "tray.and.arrow.down.fill")
                        .font(theme.textFont(.subheadline, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(theme.card, in: RoundedRectangle(cornerRadius: 3, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .strokeBorder(theme.panelFrame, lineWidth: 1.1)
                        }
                }
                .buttonStyle(ThemedPressStyle())
            }

            // Saved Commute Profiles
            if !store.savedProfiles.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("已收藏通勤方案（轻点一键切换）")
                        .font(theme.textFont(.caption, weight: .semibold))
                        .foregroundStyle(.secondary)

                    ForEach(store.savedProfiles) { profile in
                        HStack(spacing: 10) {
                            Button {
                                AppHaptics.primaryAction()
                                withAnimation(.snappy(duration: 0.22)) {
                                    store.applyProfile(profile)
                                }
                                showToast("已切换至「\(profile.name)」")
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(profile.name)
                                        .font(theme.textFont(.subheadline, weight: .semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text("\(profile.routeLabel) · \(profile.monthlyRides) 次/月 · \(profile.busShortLabel)")
                                        .font(theme.textFont(.caption2))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            Button(role: .destructive) {
                                AppHaptics.lightTap()
                                withAnimation(.snappy) {
                                    store.deleteProfile(id: profile.id)
                                }
                            } label: {
                                Image(systemName: "trash")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .padding(6)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("删除方案")
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(AppSurface.tertiaryFill.opacity(0.65), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            }

            // Saved Monthly Pass Calculation Snapshots
            if !store.passSnapshots.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("历史测算快照（最近 \(min(store.passSnapshots.count, 5)) 条）")
                        .font(theme.textFont(.caption, weight: .semibold))
                        .foregroundStyle(.secondary)

                    ForEach(store.passSnapshots.prefix(5)) { snap in
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(snap.title)
                                        .font(theme.textFont(.caption, weight: .semibold))
                                        .foregroundStyle(.primary)
                                    Text(snap.bestPlanTitle)
                                        .font(theme.textFont(.caption2, weight: .bold))
                                        .foregroundStyle(.tint)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.accentColor.opacity(0.12), in: Capsule())
                                }
                                Text("\(snap.routeSummary) · \(snap.monthlyRides)次 · 实付 ¥\(String(format: "%.1f", snap.bestCost))（常规 ¥\(String(format: "%.1f", snap.regularCost))）")
                                    .font(theme.textFont(.caption2, monospacedDigits: true))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 6)
                            Button(role: .destructive) {
                                AppHaptics.lightTap()
                                withAnimation(.snappy) {
                                    store.deletePassSnapshot(id: snap.id)
                                }
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(AppSurface.tertiaryFill.opacity(0.5), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            }

            Divider()

            // Direct entry to Offline Backup & Cross-Device Sync
            NavigationLink {
                BackupSyncView()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "externaldrive.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.tint)
                        .frame(width: 28, height: 28)
                        .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text("离线备份与跨设备同步")
                            .font(theme.textFont(.subheadline, weight: .semibold))
                            .foregroundStyle(.primary)
                        Text("导出单文件至「文件」并隔空投送同步到其他设备")
                            .font(theme.textFont(.caption))
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .themedCard(theme)
    }

    private func showToast(_ message: String) {
        toastMessage = message
        toastAt = .now
    }
}
