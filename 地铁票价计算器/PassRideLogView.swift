import SwiftUI

// MARK: - Purchased Pass Registration / Edit Sheet

struct PurchasedPassSetupSheet: View {
    @Environment(CommuteStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var totalRides: Int = 45
    @State private var ridesText: String = "45"
    @State private var priceText: String = "210"
    @State private var activationDate: Date = .now
    @State private var validDays: Int = 30
    @State private var resetLogsOnSave: Bool = false
    @State private var confirmingClearPass: Bool = false

    private var parsedPrice: Double {
        let cleaned = priceText.trimmingCharacters(in: .whitespacesAndNewlines)
        return max(0, Double(cleaned) ?? PurchasedMetroPass.suggestedPrice(for: totalRides))
    }

    private var previewPass: PurchasedMetroPass {
        PurchasedMetroPass(
            isRegistered: true,
            totalRides: max(1, min(300, totalRides)),
            price: parsedPrice,
            activationDate: activationDate,
            validDays: max(1, min(365, validDays))
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                // Quick-fill official 2026 tiers
                Section {
                    GlassEffectContainer(spacing: 8) {
                        HStack(spacing: 8) {
                            ForEach(MetroPassTier.allCases) { tier in
                                let selected = totalRides == tier.rides && abs(parsedPrice - tier.price) < 0.01
                                Button {
                                    AppHaptics.selection()
                                    totalRides = tier.rides
                                    ridesText = "\(tier.rides)"
                                    priceText = String(format: "%.0f", tier.price)
                                    validDays = 30
                                } label: {
                                    VStack(spacing: 2) {
                                        Text("\(tier.rides)次")
                                            .font(.caption.weight(.bold))
                                        Text("¥\(Int(tier.price))")
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(selected ? .white.opacity(0.92) : .secondary)
                                    }
                                    .foregroundStyle(selected ? .white : .primary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .background(selected ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .glassEffect(
                                        selected ? .regular.tint(.accentColor).interactive() : .regular.interactive(),
                                        in: .rect(cornerRadius: 12)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
                } header: {
                    Text("2026 官方档位快捷填入")
                } footer: {
                    Text("轻点可一键填入官方次卡次数与价格，也可在下方自由手动录入。")
                }

                // Manual Entry: Total Rides & Price
                Section("手动录入次卡次数与价格") {
                    HStack {
                        Label("次卡总次数", systemImage: "ticket.fill")
                        Spacer(minLength: 10)
                        TextField("45", text: $ridesText)
                            #if os(iOS)
                            .keyboardType(.numberPad)
                            #endif
                            .multilineTextAlignment(.trailing)
                            .font(.body.weight(.semibold).monospacedDigit())
                            .frame(width: 64)
                            .onChange(of: ridesText) { _, newValue in
                                if let val = Int(newValue.filter(\.isNumber)), val >= 1, val <= 300 {
                                    totalRides = val
                                }
                            }
                        Text("次")
                            .foregroundStyle(.secondary)
                        Stepper("", value: $totalRides, in: 1...300)
                            .labelsHidden()
                            .onChange(of: totalRides) { _, newVal in
                                if ridesText != "\(newVal)" {
                                    ridesText = "\(newVal)"
                                }
                            }
                    }

                    HStack {
                        Label("次卡花费价格", systemImage: "yensign.circle.fill")
                        Spacer(minLength: 10)
                        Text("¥")
                            .foregroundStyle(.secondary)
                        TextField("210", text: $priceText)
                            #if os(iOS)
                            .keyboardType(.decimalPad)
                            #endif
                            .multilineTextAlignment(.trailing)
                            .font(.body.weight(.semibold).monospacedDigit())
                            .frame(width: 84)
                        Text("元")
                            .foregroundStyle(.secondary)
                    }

                    let unitPrice = totalRides > 0 ? parsedPrice / Double(totalRides) : 0
                    LabeledContent("满用单次折合价") {
                        Text("¥\(String(format: "%.2f", unitPrice)) / 次")
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.tint)
                    }
                }

                // Activation Date & Validity
                Section {
                    DatePicker(
                        "次卡激活日期",
                        selection: $activationDate,
                        displayedComponents: .date
                    )
                    .environment(\.locale, Locale(identifier: "zh_CN"))

                    HStack(spacing: 8) {
                        Text("快捷日期")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        quickDateButton("今天") { activationDate = .now }
                        quickDateButton("昨天") {
                            activationDate = Calendar.current.date(byAdding: .day, value: -1, to: .now) ?? .now
                        }
                        quickDateButton("本月1日") {
                            let cal = Calendar.current
                            let comps = cal.dateComponents([.year, .month], from: .now)
                            activationDate = cal.date(from: comps) ?? .now
                        }
                    }

                    Stepper(value: $validDays, in: 1...90) {
                        HStack {
                            Text("有效天数")
                            Spacer()
                            Text("\(validDays) 个自然日")
                                .font(.subheadline.weight(.semibold).monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }

                    LabeledContent("有效期至") {
                        Text(formatDate(previewPass.expirationDate))
                            .font(.subheadline.monospacedDigit())
                    }

                    LabeledContent("预计剩余可用天数") {
                        let rem = previewPass.remainingDays()
                        let until = previewPass.daysUntilActivation()
                        Text(until > 0 ? "\(until) 天后生效（共 \(rem) 天）" : "剩余 \(rem) 天")
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(rem > 0 ? .green : .red)
                    }
                } header: {
                    Text("激活日期与有效期")
                } footer: {
                    Text("上海地铁电子计次票自激活当日及之后 30 个自然日内有效。")
                }

                if !store.rideLogs.isEmpty {
                    Section {
                        Toggle(isOn: $resetLogsOnSave) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("按新一张次卡重新计次")
                                Text("开启后保存将清空当前已登记的 \(store.rideLogs.count) 条乘车记录")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                if store.purchasedPass.isRegistered {
                    Section {
                        Button(role: .destructive) {
                            confirmingClearPass = true
                        } label: {
                            Label("重置已购次卡与乘车记录", systemImage: "trash")
                        }
                    }
                }
            }
            .navigationTitle(store.purchasedPass.isRegistered ? "编辑已购次卡" : "登记已购次卡")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let finalRides = max(1, min(300, Int(ridesText.filter(\.isNumber)) ?? totalRides))
                        store.updatePurchasedPass(
                            totalRides: finalRides,
                            price: parsedPrice,
                            activationDate: activationDate,
                            validDays: validDays,
                            resetRideLogs: resetLogsOnSave
                        )
                        AppHaptics.success()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                let p = store.purchasedPass
                totalRides = p.totalRides
                ridesText = "\(p.totalRides)"
                priceText = CommuteStore.formatYuan(p.price)
                activationDate = p.activationDate
                validDays = p.validDays
            }
            .confirmationDialog(
                "确认重置已购次卡并清空乘车记录？",
                isPresented: $confirmingClearPass,
                titleVisibility: .visible
            ) {
                Button("确认重置", role: .destructive) {
                    store.resetPurchasedPass()
                    AppHaptics.lightTap()
                    dismiss()
                }
                Button("取消", role: .cancel) {}
            }
        }
    }

    private func quickDateButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title) {
            AppHaptics.selection()
            action()
        }
        .font(.caption.weight(.medium))
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(AppSurface.tertiaryFill, in: Capsule())
        .buttonStyle(.plain)
    }

    private func formatDate(_ date: Date) -> String {
        date.formatted(.dateTime.year().month().day().locale(Locale(identifier: "zh_CN")))
    }
}

// MARK: - Ride Registration & Pass Usage Page ("乘车信息登记")

struct PassRideLogView: View {
    @Environment(CommuteStore.self) private var store

    @State private var originID: Int = 0
    @State private var destID: Int = 1
    @State private var originText: String = ""
    @State private var destText: String = ""
    @State private var fareOffset: Int = 0
    @State private var hasBusBefore: Bool = false
    @State private var hasBusAfter: Bool = false
    @State private var rideBusFare: Double = 2.0
    @State private var rideDate: Date = .now
    @State private var isRoundTrip: Bool = false

    @State private var pickerTarget: PickerTarget?
    @State private var showingPassSetup = false
    @State private var confirmingClearLogs = false
    @State private var toastAt: Date?
    @State private var toastMessage = ""
    @FocusState private var focusedField: RideField?

    private enum PickerTarget: Identifiable {
        case origin
        case destination
        var id: Self { self }
    }

    private enum RideField: Hashable {
        case origin
        case destination
    }

    private var currentRoute: MetroRouteResult? {
        store.network.shortestRoute(from: originID, to: destID)
    }

    private var effectiveSingleFare: Int {
        max(3, (currentRoute?.fare2026 ?? 6) + fareOffset)
    }

    private var originSuggestions: [MetroStation] {
        guard focusedField == .origin else { return [] }
        let currentName = store.network.station(for: originID)?.name ?? ""
        let trimmed = originText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != currentName else { return [] }
        return Array(store.network.searchStations(query: trimmed, lineID: nil).prefix(5))
    }

    private var destSuggestions: [MetroStation] {
        guard focusedField == .destination else { return [] }
        let currentName = store.network.station(for: destID)?.name ?? ""
        let trimmed = destText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != currentName else { return [] }
        return Array(store.network.searchStations(query: trimmed, lineID: nil).prefix(5))
    }

    var body: some View {
        let summary = store.purchasedPassSummary()

        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // 1. Live Purchased Pass Summary & Break-even Comparison
                passStatusSummaryCard(summary: summary)

                // 2. Ride Registration Form (Origin/Dest + Before/After Bus Transfers)
                rideRegistrationCard(summary: summary)

                // 3. Registered Ride History
                rideHistoryCard(summary: summary)

                // 4. Secondary Tools Entry (购前四档对比 & 离线备份同步)
                toolsShortcutCard
            }
            .frame(maxWidth: 680)
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 32)
            .frame(maxWidth: .infinity)
        }
        .background(AppSurface.groupedBackground.ignoresSafeArea())
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("乘车信息登记")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.large)
        #endif
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    AppHaptics.lightTap()
                    showingPassSetup = true
                } label: {
                    Label("编辑次卡", systemImage: "slider.horizontal.3")
                }

                NavigationLink {
                    PassPlannerView()
                } label: {
                    Label("购前测算", systemImage: "chart.xyaxis.line")
                }
            }
        }
        .sheet(isPresented: $showingPassSetup) {
            PurchasedPassSetupSheet()
        }
        .sheet(item: $pickerTarget) { target in
            StationPickerSheet(
                title: target == .origin ? "选择乘车出发站" : "选择乘车目的站",
                selectedStationID: target == .origin ? originID : destID
            ) { selectedID in
                if target == .origin {
                    originID = selectedID
                    originText = store.network.station(for: selectedID)?.name ?? ""
                } else {
                    destID = selectedID
                    destText = store.network.station(for: selectedID)?.name ?? ""
                }
                fareOffset = 0
                focusedField = nil
            }
        }
        .confirmationDialog(
            "清空全部已登记乘车记录？",
            isPresented: $confirmingClearLogs,
            titleVisibility: .visible
        ) {
            Button("确认清空", role: .destructive) {
                store.clearRideLogs()
                AppHaptics.lightTap()
                showToast("已清空乘车记录")
            }
            Button("取消", role: .cancel) {}
        }
        .onAppear {
            initializeRouteDefaults()
        }
        .onChange(of: focusedField) { oldValue, newValue in
            if oldValue == .origin && newValue != .origin {
                commitTypedStation(isOrigin: true)
            }
            if oldValue == .destination && newValue != .destination {
                commitTypedStation(isOrigin: false)
            }
        }
        .overlay(alignment: .bottom) {
            if toastAt != nil {
                Label(toastMessage, systemImage: "checkmark.circle.fill")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .glassEffect(.regular, in: .capsule)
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
    }

    // MARK: - 1. Purchased Pass Summary Card

    private func passStatusSummaryCard(summary: PurchasedPassUsageSummary) -> some View {
        let pass = store.purchasedPass
        let statusText = pass.statusText()
        let statusColor: Color = pass.isExpired() ? .red : (pass.isRegistered ? .green : .orange)

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(pass.isRegistered ? "\(pass.totalRides)次卡" : "未登记次卡")
                            .font(.headline)
                        Text(statusText)
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(statusColor)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(statusColor.opacity(0.14), in: Capsule())
                    }

                    if pass.isRegistered {
                        Text("激活日 \(shortDate(pass.activationDate)) · 有效期至 \(shortDate(pass.expirationDate))")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    } else {
                        Text("点击右侧「编辑次卡」录入次卡次数、花费与激活日期")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer(minLength: 8)

                Button {
                    AppHaptics.lightTap()
                    showingPassSetup = true
                } label: {
                    Label(pass.isRegistered ? "编辑次卡" : "登记次卡", systemImage: "pencil")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.glass)
            }

            // 4 Core Metrics Grid
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                metricBox(
                    title: "剩余可用天数",
                    value: "\(summary.remainingDays) 天",
                    subtitle: pass.daysUntilActivation() > 0 ? "\(pass.daysUntilActivation())天后激活" : "共 \(summary.validDays) 天有效期",
                    tint: summary.remainingDays <= 5 ? .orange : .blue
                )

                metricBox(
                    title: "剩余可用次数",
                    value: "\(summary.remainingRides) 次",
                    subtitle: "已乘 \(summary.usedRides) / \(summary.totalRides) 次",
                    tint: summary.remainingRides == 0 ? .orange : .green
                )

                metricBox(
                    title: "次卡花费价格",
                    value: "¥\(CommuteStore.formatYuan(summary.passPrice))",
                    subtitle: summary.hasBusTransfers
                        ? "另付公交原价 ¥\(CommuteStore.formatYuan(summary.passBusCashCost))"
                        : "折合 ¥\(String(format: "%.2f", summary.passPrice / Double(max(1, summary.totalRides))))/次",
                    tint: .purple
                )

                metricBox(
                    title: "已乘正常刷卡价",
                    value: "¥\(String(format: "%.1f", summary.hasBusTransfers ? summary.normalTotalWithBus : summary.normalMetroTotal))",
                    subtitle: normalPriceFootnote(summary: summary),
                    tint: .accentColor
                )
            }

            // Break-even Progress Bar
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(summary.isBrokenEven ? "次卡已回本" : "回本进度")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(summary.isBrokenEven ? .green : .secondary)
                    Spacer()
                    if summary.isBrokenEven {
                        Text("已净省 ¥\(String(format: "%.1f", summary.netSavingsVsPass))")
                            .font(.caption.weight(.bold).monospacedDigit())
                            .foregroundStyle(.green)
                    } else {
                        Text("已抵回 ¥\(String(format: "%.1f", summary.effectivePassRecovered)) · 还差 ¥\(String(format: "%.1f", max(0, -summary.netSavingsVsPass))) 回本")
                            .font(.caption.weight(.medium).monospacedDigit())
                            .foregroundStyle(.primary)
                    }
                }

                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(AppSurface.tertiaryFill)
                        Capsule()
                            .fill(summary.isBrokenEven ? Color.green : Color.accentColor)
                            .frame(width: max(8, proxy.size.width * summary.breakEvenProgress))
                    }
                }
                .frame(height: 8)
                .animation(.snappy(duration: 0.3), value: summary.breakEvenProgress)

                if summary.hasBusTransfers {
                    Text("核算口径：已乘正常刷卡含前段公交→地铁 -¥\(CommuteStore.formatYuan(summary.beforeTransferSaved))、后段地铁→公交 -¥\(CommuteStore.formatYuan(summary.afterTransferSaved)) 及满 90 元 9 折 -¥\(String(format: "%.1f", summary.monthDiscountSaved))；因次卡不享公交换乘减免，次卡实际已抵回价值 = 正常刷卡总价 − 用次卡公交现金支出。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else if summary.monthDiscountSaved > 0.01 {
                    Text("已自动按自然月累计满 90 元 9 折核算正常刷卡价（9 折累计已省 ¥\(String(format: "%.1f", summary.monthDiscountSaved))）。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(12)
            .background(AppSurface.tertiaryFill.opacity(0.55), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .padding(16)
        .background(AppSurface.cardBackground, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func normalPriceFootnote(summary: PurchasedPassUsageSummary) -> String {
        if summary.usedRides == 0 {
            return "登记行程后自动累计"
        }
        if summary.hasBusTransfers {
            return "含公交 · 换乘省¥\(CommuteStore.formatYuan(summary.totalTransferSaved))"
        }
        if summary.monthDiscountSaved > 0.01 {
            return "已含满90元9折 -¥\(String(format: "%.1f", summary.monthDiscountSaved))"
        }
        return "2026 新规单程累计"
    }

    private func metricBox(title: String, value: String, subtitle: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.weight(.bold).monospacedDigit())
                .foregroundStyle(tint)
                .minimumScaleFactor(0.8)
                .lineLimit(1)
            Text(subtitle)
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(11)
        .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: - 2. Ride Registration Card

    private func rideRegistrationCard(summary: PurchasedPassUsageSummary) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("新增乘车行程", systemImage: "plus.circle.fill")
                    .font(.headline)
                Spacer()
                Text("单程 ¥\(effectiveSingleFare)")
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(.tint)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color.accentColor.opacity(0.12), in: Capsule())
            }

            // Origin & Destination Inputs with Pickers + Swap
            HStack(spacing: 10) {
                VStack(spacing: 10) {
                    rideStationInput(
                        dotColor: .green,
                        label: "出发站",
                        text: $originText,
                        field: .origin,
                        suggestions: originSuggestions,
                        onPickSheet: {
                            AppHaptics.lightTap()
                            focusedField = nil
                            pickerTarget = .origin
                        },
                        onSelectSuggestion: { st in
                            AppHaptics.selection()
                            originID = st.id
                            originText = st.name
                            fareOffset = 0
                            focusedField = nil
                        }
                    )

                    rideStationInput(
                        dotColor: .red,
                        label: "目的站",
                        text: $destText,
                        field: .destination,
                        suggestions: destSuggestions,
                        onPickSheet: {
                            AppHaptics.lightTap()
                            focusedField = nil
                            pickerTarget = .destination
                        },
                        onSelectSuggestion: { st in
                            AppHaptics.selection()
                            destID = st.id
                            destText = st.name
                            fareOffset = 0
                            focusedField = nil
                        }
                    )
                }

                Button {
                    AppHaptics.selection()
                    focusedField = nil
                    withAnimation(.snappy(duration: 0.22)) {
                        swap(&originID, &destID)
                        swap(&originText, &destText)
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 42, height: 42)
                }
                .buttonStyle(.glass)
                .clipShape(Circle())
                .accessibilityLabel("互换起止站")
            }

            // Route Info & ±1 Boundary Calibration
            if let route = currentRoute {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("2026 票价 ¥\(effectiveSingleFare)（旧票价 ¥\(route.fareOld)）")
                            .font(.caption.weight(.semibold).monospacedDigit())
                        Text("\(String(format: "%.1f", route.distanceKm)) km · 共 \(route.stops) 站 · 换乘 \(route.transferCount) 次")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    GlassEffectContainer(spacing: 6) {
                        HStack(spacing: 6) {
                            Button {
                                if effectiveSingleFare > 3 {
                                    AppHaptics.lightTap()
                                    fareOffset -= 1
                                }
                            } label: {
                                Image(systemName: "minus")
                                    .font(.caption2.weight(.bold))
                                    .frame(width: 26, height: 26)
                            }
                            .buttonStyle(.glass)
                            .clipShape(Circle())

                            if fareOffset != 0 {
                                Button("重置") {
                                    AppHaptics.lightTap()
                                    fareOffset = 0
                                }
                                .font(.caption2.weight(.semibold))
                                .buttonStyle(.glass)
                            }

                            Button {
                                AppHaptics.lightTap()
                                fareOffset += 1
                            } label: {
                                Image(systemName: "plus")
                                    .font(.caption2.weight(.bold))
                                    .frame(width: 26, height: 26)
                            }
                            .buttonStyle(.glass)
                            .clipShape(Circle())
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(AppSurface.tertiaryFill.opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            // Before & After Bus Transfer Toggles
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("前后公交换乘（120 分钟 -¥1）", systemImage: "bus.fill")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    if hasBusBefore || hasBusAfter {
                        Text("正常刷卡省 ¥\((hasBusBefore ? 1 : 0) + (hasBusAfter ? 1 : 0))")
                            .font(.caption2.weight(.bold).monospacedDigit())
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.orange.opacity(0.14), in: Capsule())
                    }
                }

                Toggle(isOn: $hasBusBefore.animation(.snappy)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("进站前换乘：公交 → 地铁")
                            .font(.subheadline.weight(.medium))
                        Text("正常刷卡时地铁票先立减 ¥1 再计入满 90 元 9 折")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .tint(.orange)

                Divider()

                Toggle(isOn: $hasBusAfter.animation(.snappy)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("出站后换乘：地铁 → 公交")
                            .font(.subheadline.weight(.medium))
                        Text("正常刷卡时后段公交立减 ¥1（次卡不享该优惠）")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .tint(.orange)

                if hasBusBefore || hasBusAfter {
                    HStack {
                        Text("公交单程票价")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Picker("公交票价", selection: $rideBusFare) {
                            Text("¥1").tag(1.0)
                            Text("¥2").tag(2.0)
                            Text("¥3").tag(3.0)
                            Text("¥4").tag(4.0)
                        }
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 190)
                    }
                    .padding(.top, 2)
                }
            }
            .padding(12)
            .background(AppSurface.tertiaryFill.opacity(0.55), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            // Ride Date & One-way / Round-trip Selector
            VStack(spacing: 10) {
                HStack {
                    Label("乘车日期", systemImage: "calendar")
                        .font(.subheadline.weight(.medium))
                    Spacer()
                    DatePicker("", selection: $rideDate, displayedComponents: .date)
                        .labelsHidden()
                        .environment(\.locale, Locale(identifier: "zh_CN"))
                }

                Picker("登记方式", selection: $isRoundTrip) {
                    Text("单程（扣 1 次）").tag(false)
                    Text("往返（扣 2 次）").tag(true)
                }
                .pickerStyle(.segmented)
            }

            // Primary Submit CTA
            Button {
                focusedField = nil
                commitTypedStation(isOrigin: true)
                commitTypedStation(isOrigin: false)
                store.addRideRecord(
                    originID: originID,
                    destID: destID,
                    singleFare: effectiveSingleFare,
                    hasBusBefore: hasBusBefore,
                    hasBusAfter: hasBusAfter,
                    busFare: rideBusFare,
                    date: rideDate,
                    roundTrip: isRoundTrip
                )
                AppHaptics.success()
                let originName = store.network.station(for: originID)?.name ?? ""
                let destName = store.network.station(for: destID)?.name ?? ""
                showToast(isRoundTrip ? "已登记往返：\(originName) ↔ \(destName)" : "已登记：\(originName) → \(destName)")
            } label: {
                HStack {
                    Image(systemName: isRoundTrip ? "arrow.left.arrow.right.circle.fill" : "checkmark.circle.fill")
                    Text(isRoundTrip ? "登记往返行程（扣 2 次）" : "登记本次乘车（扣 1 次）")
                        .fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }
            .buttonStyle(.glassProminent)
            .disabled(originID == destID)

            if summary.remainingRides == 0 && store.purchasedPass.isRegistered {
                Label("当前已购次卡次数已全部用完，继续登记将按超次记录。", systemImage: "info.circle")
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
        }
        .padding(16)
        .background(AppSurface.cardBackground, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    // MARK: - 3. Registered Ride History Card

    private func rideHistoryCard(summary: PurchasedPassUsageSummary) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("已登记乘车记录（\(store.rideLogs.count) 次）", systemImage: "list.bullet.rectangle.portrait.fill")
                    .font(.headline)
                Spacer()
                if !store.rideLogs.isEmpty {
                    Button("清空", role: .destructive) {
                        confirmingClearLogs = true
                    }
                    .font(.caption.weight(.semibold))
                }
            }

            if store.rideLogs.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "tram.fill")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                    Text("还没有登记乘车行程")
                        .font(.subheadline.weight(.medium))
                    Text("在上方选择起止站与前后公交换乘信息后，点击「登记本次乘车」即可自动累计正常刷卡价并计算回本进度。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            } else {
                VStack(spacing: 8) {
                    ForEach(store.rideLogs) { ride in
                        let normalMetro = summary.perRideNormalMetro[ride.id] ?? Double(ride.singleFare)
                        HStack(alignment: .center, spacing: 10) {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text("\(ride.originName) → \(ride.destName)")
                                        .font(.subheadline.weight(.semibold))
                                        .lineLimit(1)
                                    if let badge = ride.busTransferBadge {
                                        Text(badge)
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(.orange)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.orange.opacity(0.14), in: Capsule())
                                    }
                                }

                                HStack(spacing: 8) {
                                    Text(shortDate(ride.date))
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                    Text("原价 ¥\(ride.singleFare)")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                    Text("正常刷卡地铁 ¥\(String(format: "%.1f", normalMetro))")
                                        .font(.caption2.weight(.semibold).monospacedDigit())
                                        .foregroundStyle(.tint)
                                }
                            }

                            Spacer(minLength: 6)

                            Button {
                                AppHaptics.selection()
                                if let a = store.network.stationID(named: ride.originName),
                                   let b = store.network.stationID(named: ride.destName) {
                                    originID = a
                                    destID = b
                                    originText = ride.originName
                                    destText = ride.destName
                                    hasBusBefore = ride.hasBusBefore
                                    hasBusAfter = ride.hasBusAfter
                                    rideBusFare = ride.busFare
                                    fareOffset = 0
                                    showToast("已填入该行程，点上方按钮可再记一趟")
                                }
                            } label: {
                                Image(systemName: "arrow.uturn.up.circle")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("复用此行程")

                            Button(role: .destructive) {
                                AppHaptics.lightTap()
                                withAnimation(.snappy) {
                                    store.deleteRideRecord(id: ride.id)
                                }
                            } label: {
                                Image(systemName: "trash")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .padding(4)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("删除行程")
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(AppSurface.tertiaryFill.opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
            }
        }
        .padding(16)
        .background(AppSurface.cardBackground, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    // MARK: - 4. Secondary Tools Card

    private var toolsShortcutCard: some View {
        VStack(spacing: 0) {
            NavigationLink {
                PassPlannerView()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "chart.xyaxis.line")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.tint)
                        .frame(width: 28, height: 28)
                        .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("2026 四档次卡购前对比")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text("按月通勤次数与曲线图测算哪一档最划算")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Divider().padding(.leading, 52)

            NavigationLink {
                BackupSyncView()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "externaldrive.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.green)
                        .frame(width: 28, height: 28)
                        .background(Color.green.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("本机存储与离线跨设备同步")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text("次卡信息与乘车记录已自动本地保存，支持单文件备份同步")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .background(AppSurface.cardBackground, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    // MARK: - Inline Station Field

    private func rideStationInput(
        dotColor: Color,
        label: String,
        text: Binding<String>,
        field: RideField,
        suggestions: [MetroStation],
        onPickSheet: @escaping () -> Void,
        onSelectSuggestion: @escaping (MetroStation) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 9, height: 9)

                Text(label)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 40, alignment: .leading)

                TextField("输入站名/拼音", text: text)
                    .font(.body.weight(.medium))
                    .focused($focusedField, equals: field)
                    .submitLabel(.done)
                    .onSubmit {
                        commitTypedStation(isOrigin: field == .origin)
                        focusedField = nil
                    }

                Button(action: onPickSheet) {
                    Label("选站", systemImage: "line.3.horizontal.decrease.circle")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                }
                .buttonStyle(.glass)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(AppSurface.tertiaryFill.opacity(0.75), in: RoundedRectangle(cornerRadius: 13, style: .continuous))

            if !suggestions.isEmpty {
                VStack(spacing: 0) {
                    ForEach(suggestions) { st in
                        Button {
                            onSelectSuggestion(st)
                        } label: {
                            HStack(spacing: 8) {
                                Text(st.name)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                                Spacer()
                                HStack(spacing: 4) {
                                    ForEach(st.lineIDs.prefix(3), id: \.self) { lid in
                                        if let line = store.network.line(for: lid) {
                                            LineBadgePill(line: line)
                                        }
                                    }
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if st.id != suggestions.last?.id {
                            Divider().padding(.leading, 12)
                        }
                    }
                }
                .background(AppSurface.cardBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.secondary.opacity(0.2), lineWidth: 0.75)
                }
            }
        }
    }

    // MARK: - Helpers

    private func initializeRouteDefaults() {
        if let last = store.rideLogs.first,
           let a = store.network.stationID(named: last.originName),
           let b = store.network.stationID(named: last.destName) {
            originID = a
            destID = b
            originText = last.originName
            destText = last.destName
            hasBusBefore = last.hasBusBefore
            hasBusAfter = last.hasBusAfter
            rideBusFare = last.busFare
        } else {
            originID = store.calcOriginID
            destID = store.calcDestID
            originText = store.network.station(for: originID)?.name ?? "人民广场"
            destText = store.network.station(for: destID)?.name ?? "张江高科"
        }
    }

    private func commitTypedStation(isOrigin: Bool) {
        let raw = (isOrigin ? originText : destText).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else {
            originText = store.network.station(for: originID)?.name ?? ""
            destText = store.network.station(for: destID)?.name ?? ""
            return
        }
        if let first = store.network.searchStations(query: raw, lineID: nil).first {
            if isOrigin {
                originID = first.id
                originText = first.name
            } else {
                destID = first.id
                destText = first.name
            }
            fareOffset = 0
        } else {
            originText = store.network.station(for: originID)?.name ?? ""
            destText = store.network.station(for: destID)?.name ?? ""
        }
    }

    private func shortDate(_ date: Date) -> String {
        date.formatted(.dateTime.month().day().locale(Locale(identifier: "zh_CN")))
    }

    private func showToast(_ message: String) {
        toastMessage = message
        toastAt = .now
    }
}
