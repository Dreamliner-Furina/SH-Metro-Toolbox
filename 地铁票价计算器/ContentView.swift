import SwiftUI

struct ContentView: View {
    @Environment(CommuteStore.self) private var store

    @State private var showingPolicy = false
    @State private var showingPassSetup = false
    @State private var pickerTarget: CalcPickerTarget?
    @State private var passNavigationPath: [PassRouteDestination] = []

    // Inline typing state for Origin / Destination ("可以选择或输入首末站计算票价")
    @State private var originText = ""
    @State private var destText = ""
    @FocusState private var focusedField: CalcField?

    private enum CalcPickerTarget: Identifiable {
        case origin
        case destination
        var id: Self { self }
    }

    private enum CalcField: Hashable {
        case origin
        case destination
    }

    private enum PassRouteDestination: Hashable {
        case rideLog
        case plannerOverview
        case plannerFocused(MetroPassTier)
        case backupSync
    }

    private var originSuggestions: [MetroStation] {
        guard focusedField == .origin else { return [] }
        let currentName = store.network.station(for: store.calcOriginID)?.name ?? ""
        let trimmed = originText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != currentName else { return [] }
        return Array(store.network.searchStations(query: trimmed, lineID: nil).prefix(6))
    }

    private var destSuggestions: [MetroStation] {
        guard focusedField == .destination else { return [] }
        let currentName = store.network.station(for: store.calcDestID)?.name ?? ""
        let trimmed = destText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != currentName else { return [] }
        return Array(store.network.searchStations(query: trimmed, lineID: nil).prefix(6))
    }

    var body: some View {
        NavigationStack(path: $passNavigationPath) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // 1. 首页最上面：次卡信息总览与进入入口
                    passHeroSection

                    // 2. 首页下面：首末站票价计算器
                    fareCalculatorSection
                }
                .frame(maxWidth: 680)
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 28)
                .frame(maxWidth: .infinity)
            }
            .background(AppSurface.groupedBackground.ignoresSafeArea())
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("上海地铁优惠计算器")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.large)
            #endif
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        AppHaptics.lightTap()
                        passNavigationPath.append(.backupSync)
                    } label: {
                        Label("备份与同步", systemImage: "externaldrive")
                    }

                    Button {
                        AppHaptics.lightTap()
                        showingPolicy = true
                    } label: {
                        Label("2026 新规", systemImage: "info.circle")
                    }
                }
            }
            .navigationDestination(for: PassRouteDestination.self) { dest in
                switch dest {
                case .rideLog:
                    PassRideLogView()
                case .plannerOverview:
                    PassPlannerView()
                case .plannerFocused(let tier):
                    PassPlannerView(initialFocusTier: tier)
                case .backupSync:
                    BackupSyncView()
                }
            }
            .sheet(isPresented: $showingPolicy) {
                PolicySheetView()
            }
            .sheet(isPresented: $showingPassSetup) {
                PurchasedPassSetupSheet()
            }
            .sheet(item: $pickerTarget) { target in
                StationPickerSheet(
                    title: target == .origin ? "选择出发站" : "选择目的站",
                    selectedStationID: target == .origin ? store.calcOriginID : store.calcDestID
                ) { selectedID in
                    if target == .origin {
                        store.calcOriginID = selectedID
                        originText = store.network.station(for: selectedID)?.name ?? ""
                    } else {
                        store.calcDestID = selectedID
                        destText = store.network.station(for: selectedID)?.name ?? ""
                    }
                    store.calcFareOffset = 0
                    focusedField = nil
                    store.recordRecentQuery(originID: store.calcOriginID, destID: store.calcDestID)
                }
            }
            .onAppear {
                syncTextFieldsFromStore()
            }
            .onChange(of: store.calcOriginID) { _, _ in
                syncTextFieldsFromStore()
            }
            .onChange(of: store.calcDestID) { _, _ in
                syncTextFieldsFromStore()
            }
            .onChange(of: focusedField) { oldValue, newValue in
                if oldValue == .origin && newValue != .origin {
                    commitTypedStation(isOrigin: true)
                }
                if oldValue == .destination && newValue != .destination {
                    commitTypedStation(isOrigin: false)
                }
            }
        }
    }

    // MARK: - Top Section: Purchased Pass Registration & Ride Log Entry (Liquid Glass Hero)

    private var passHeroSection: some View {
        let pass = store.purchasedPass
        let summary = store.purchasedPassSummary()
        let statusColor: Color = pass.isExpired() ? .red : (pass.isRegistered ? .green : .orange)
        let normalDisplayTotal = summary.hasBusTransfers ? summary.normalTotalWithBus : summary.normalMetroTotal

        return VStack(alignment: .leading, spacing: 14) {
            // Header row: Badge + Title + Manual Pass Setup button
            HStack(alignment: .top, spacing: 10) {
                Button {
                    AppHaptics.primaryAction()
                    passNavigationPath.append(.rideLog)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            HStack(spacing: 5) {
                                Image(systemName: "ticket.fill")
                                    .font(.caption.weight(.bold))
                                Text(pass.isRegistered ? "\(pass.totalRides)次卡" : "电子计次票")
                                    .font(.caption.weight(.semibold))
                            }
                            .foregroundStyle(.tint)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Color.accentColor.opacity(0.13), in: Capsule())

                            Text(pass.statusText())
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(statusColor)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(statusColor.opacity(0.14), in: Capsule())
                        }

                        Text("已购次卡信息登记")
                            .font(.title3.weight(.bold))
                            .foregroundStyle(.primary)
                            .padding(.top, 2)

                        Text(pass.isRegistered
                             ? "激活日 \(shortDate(pass.activationDate)) · 有效期至 \(shortDate(pass.expirationDate))"
                             : "点右侧「录入次卡」填写次数与激活日，点卡片登记乘车行程")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button {
                    AppHaptics.lightTap()
                    showingPassSetup = true
                } label: {
                    Label(pass.isRegistered ? "编辑" : "录入次卡", systemImage: "pencil")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.glass)
            }

            // Tappable Core Metrics Grid -> Pushes into 乘车信息登记 (PassRideLogView)
            Button {
                AppHaptics.primaryAction()
                passNavigationPath.append(.rideLog)
            } label: {
                VStack(alignment: .leading, spacing: 12) {
                    // 4 Required Metrics: Remaining Days, Remaining Rides, Pass Price, Normal Card Price
                    GlassEffectContainer(spacing: 8) {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                            homePassMetricTile(
                                title: "剩余可用天数",
                                value: "\(summary.remainingDays) 天",
                                subtitle: pass.daysUntilActivation() > 0
                                    ? "\(pass.daysUntilActivation())天后激活"
                                    : "共 \(summary.validDays) 个自然日",
                                tint: summary.remainingDays <= 5 ? .orange : .blue
                            )

                            homePassMetricTile(
                                title: "剩余可用次数",
                                value: "\(summary.remainingRides) / \(summary.totalRides) 次",
                                subtitle: "已登记乘车 \(summary.usedRides) 次",
                                tint: summary.remainingRides == 0 ? .orange : .green
                            )

                            homePassMetricTile(
                                title: "次卡花费价格",
                                value: "¥\(CommuteStore.formatYuan(summary.passPrice))",
                                subtitle: summary.hasBusTransfers
                                    ? "另付公交原价 ¥\(CommuteStore.formatYuan(summary.passBusCashCost))"
                                    : "折合 ¥\(String(format: "%.2f", summary.passPrice / Double(max(1, summary.totalRides))))/次",
                                tint: .purple
                            )

                            homePassMetricTile(
                                title: "已乘正常刷卡价",
                                value: "¥\(String(format: "%.1f", normalDisplayTotal))",
                                subtitle: summary.usedRides == 0
                                    ? "登记行程后自动核算"
                                    : (summary.isBrokenEven
                                       ? "已回本，净省 ¥\(String(format: "%.1f", summary.netSavingsVsPass))"
                                       : "距回本还差 ¥\(String(format: "%.1f", max(0, -summary.netSavingsVsPass)))"),
                                tint: .accentColor
                            )
                        }
                    }

                    // Break-even Progress Bar + Navigation Prompt
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Image(systemName: "tram.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tint)
                            Text("登记乘车信息（起止站与前后公交换乘）")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.secondary)
                        }

                        GeometryReader { proxy in
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(AppSurface.cardBackground)
                                Capsule()
                                    .fill(summary.isBrokenEven ? Color.green : Color.accentColor)
                                    .frame(width: max(8, proxy.size.width * summary.breakEvenProgress))
                            }
                        }
                        .frame(height: 6)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(AppSurface.tertiaryFill, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                }
            }
            .buttonStyle(.plain)

            // Secondary quick link to 4-tier pre-purchase comparison
            HStack(spacing: 6) {
                Image(systemName: "info.circle")
                    .font(.caption2)
                Text("自动按满 90 元 9 折与公交换乘 -¥1 核算")
                    .font(.caption2)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Button("购前对比") {
                    AppHaptics.lightTap()
                    passNavigationPath.append(.plannerOverview)
                }
                .font(.caption2.weight(.semibold))
            }
            .foregroundStyle(.secondary)
        }
        .padding(18)
        .background(AppSurface.cardBackground, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func homePassMetricTile(title: String, value: String, subtitle: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.headline.weight(.bold).monospacedDigit())
                .foregroundStyle(tint)
                .minimumScaleFactor(0.8)
                .lineLimit(1)
            Text(subtitle)
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 11)
        .padding(.vertical, 10)
        .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 14))
    }

    private func shortDate(_ date: Date) -> String {
        date.formatted(.dateTime.month().day().locale(Locale(identifier: "zh_CN")))
    }

    // MARK: - Bottom Section: Origin / Destination Fare Calculator

    private var fareCalculatorSection: some View {
        let route = store.calcRoute
        let effFare = store.calcEffectiveFare

        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("票价计算器", systemImage: "tram.circle.fill")
                    .font(.headline)
                Spacer()
                Text("19 条线 · 415 站")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            // Origin & Destination Inputs (Type directly OR tap button to pick from line-filtered sheet)
            HStack(alignment: .center, spacing: 10) {
                VStack(spacing: 10) {
                    stationInputField(
                        dotColor: .green,
                        label: "出发站",
                        placeholder: "输入站名/拼音/首字母",
                        text: $originText,
                        focus: .origin,
                        suggestions: originSuggestions,
                        onPickSheet: {
                            AppHaptics.lightTap()
                            focusedField = nil
                            pickerTarget = .origin
                        },
                        onSelectSuggestion: { st in
                            AppHaptics.selection()
                            store.calcOriginID = st.id
                            store.calcFareOffset = 0
                            originText = st.name
                            focusedField = nil
                            store.recordRecentQuery(originID: store.calcOriginID, destID: store.calcDestID)
                        }
                    )

                    stationInputField(
                        dotColor: .red,
                        label: "目的站",
                        placeholder: "输入站名/拼音/首字母",
                        text: $destText,
                        focus: .destination,
                        suggestions: destSuggestions,
                        onPickSheet: {
                            AppHaptics.lightTap()
                            focusedField = nil
                            pickerTarget = .destination
                        },
                        onSelectSuggestion: { st in
                            AppHaptics.selection()
                            store.calcDestID = st.id
                            store.calcFareOffset = 0
                            destText = st.name
                            focusedField = nil
                            store.recordRecentQuery(originID: store.calcOriginID, destID: store.calcDestID)
                        }
                    )
                }

                Button {
                    AppHaptics.selection()
                    focusedField = nil
                    withAnimation(.snappy(duration: 0.24)) {
                        store.swapCalcStations()
                    }
                    store.recordRecentQuery(originID: store.calcOriginID, destID: store.calcDestID, fareOffset: store.calcFareOffset)
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 42, height: 42)
                }
                .buttonStyle(.glass)
                .clipShape(Circle())
                .accessibilityLabel("互换首末站")
            }

            // Popular Shanghai Routes Quick Liquid Glass Pills
            ScrollView(.horizontal, showsIndicators: false) {
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        ForEach(MetroNetwork.popularRoutes, id: \.0) { pair in
                            let isCurrent = isCurrentCalcPair(pair.0, pair.1)
                            Button("\(pair.0) ↔ \(pair.1)") {
                                AppHaptics.selection()
                                focusedField = nil
                                if let a = store.network.stationID(named: pair.0),
                                   let b = store.network.stationID(named: pair.1) {
                                    withAnimation(.snappy(duration: 0.22)) {
                                        store.calcOriginID = a
                                        store.calcDestID = b
                                        store.calcFareOffset = 0
                                    }
                                    store.recordRecentQuery(originID: a, destID: b)
                                }
                            }
                            .font(.caption.weight(isCurrent ? .bold : .medium))
                            .foregroundStyle(isCurrent ? .white : .primary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(isCurrent ? Color.accentColor : Color.clear, in: Capsule())
                            .glassEffect(
                                isCurrent ? .regular.tint(.accentColor).interactive() : .regular.interactive(),
                                in: .capsule
                            )
                        }
                    }
                    .padding(.vertical, 2)
                }
            }

            // Recent Queries (Persisted Locally & Synced via Offline Backup)
            if !store.recentQueries.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Label("近期查票（本机已保存）", systemImage: "clock.arrow.circlepath")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("备份同步") {
                            AppHaptics.lightTap()
                            passNavigationPath.append(.backupSync)
                        }
                        .font(.caption2.weight(.medium))
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(store.recentQueries.prefix(8)) { query in
                                Button {
                                    AppHaptics.selection()
                                    focusedField = nil
                                    withAnimation(.snappy(duration: 0.22)) {
                                        store.applyRecentQuery(query)
                                    }
                                } label: {
                                    Text("\(query.originName) → \(query.destName)")
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(.primary)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(AppSurface.tertiaryFill, in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }

            // Live Calculated Fare Result Box
            if let route {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("2026 新单程票价")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text("¥\(effFare)")
                                    .font(.system(size: 36, weight: .bold, design: .rounded).monospacedDigit())
                                    .foregroundStyle(.tint)

                                let diff = effFare - route.fareOld
                                Text(diff > 0 ? "旧票价 ¥\(route.fareOld) · +\(diff)元" : (diff < 0 ? "旧票价 ¥\(route.fareOld) · \(diff)元" : "与旧票价持平"))
                                    .font(.caption.weight(.medium).monospacedDigit())
                                    .foregroundStyle(diff > 0 ? .red : .secondary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(AppSurface.cardBackground, in: Capsule())
                            }
                        }

                        Spacer()

                        // ±1 RMB boundary calibration controls
                        VStack(alignment: .trailing, spacing: 4) {
                            Text("边界校准")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            GlassEffectContainer(spacing: 6) {
                                HStack(spacing: 6) {
                                    Button {
                                        if effFare > 3 {
                                            AppHaptics.lightTap()
                                            store.calcFareOffset -= 1
                                        }
                                    } label: {
                                        Image(systemName: "minus")
                                            .font(.caption.weight(.bold))
                                            .frame(width: 28, height: 28)
                                    }
                                    .buttonStyle(.glass)
                                    .clipShape(Circle())

                                    if store.calcFareOffset != 0 {
                                        Button("重置") {
                                            AppHaptics.lightTap()
                                            store.calcFareOffset = 0
                                        }
                                        .font(.caption2.weight(.semibold))
                                        .buttonStyle(.glass)
                                        .controlSize(.mini)
                                    }

                                    Button {
                                        if effFare < 20 {
                                            AppHaptics.lightTap()
                                            store.calcFareOffset += 1
                                        }
                                    } label: {
                                        Image(systemName: "plus")
                                            .font(.caption.weight(.bold))
                                            .frame(width: 28, height: 28)
                                    }
                                    .buttonStyle(.glass)
                                    .clipShape(Circle())
                                }
                            }
                        }
                    }

                    // Visual Route Schematic
                    routeSchematicView(route: route)

                    // Route Metadata
                    HStack(spacing: 14) {
                        Label("\(String(format: "%.1f", route.distanceKm)) km", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                        Label("共 \(route.stops) 站", systemImage: "tram")
                        Label("换乘 \(route.transferCount) 次", systemImage: "arrow.triangle.swap")
                    }
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)

                    // CTA: Sync route to Pass Planner and compare!
                    Button {
                        AppHaptics.primaryAction()
                        store.applyCalcRouteToPassPlanner()
                        passNavigationPath.append(.plannerOverview)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "ticket.fill")
                            Text("用此起止站测算次卡与不买卡对比")
                                .fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
                }
                .padding(14)
                .background(AppSurface.tertiaryFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
        .padding(18)
        .background(AppSurface.cardBackground, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    @ViewBuilder
    private func stationInputField(
        dotColor: Color,
        label: String,
        placeholder: String,
        text: Binding<String>,
        focus: CalcField,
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
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 42, alignment: .leading)

                TextField(placeholder, text: text)
                    .font(.body.weight(.semibold))
                    .focused($focusedField, equals: focus)
                    .submitLabel(.done)
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
                    .autocorrectionDisabled()
                    .onSubmit {
                        commitTypedStation(isOrigin: focus == .origin)
                    }

                Button(action: onPickSheet) {
                    Label("选站", systemImage: "line.3.horizontal.decrease.circle")
                        .labelStyle(.titleAndIcon)
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.glass)
                .controlSize(.small)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(AppSurface.tertiaryFill, in: RoundedRectangle(cornerRadius: 13, style: .continuous))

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
                                Text(st.initials.uppercased())
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                HStack(spacing: 3) {
                                    ForEach(st.lineIDs, id: \.self) { lid in
                                        if let line = store.network.line(for: lid) {
                                            LineBadgePill(line: line, compact: true)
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

    private func routeSchematicView(route: MetroRouteResult) -> some View {
        let originName = store.network.station(for: route.originID)?.name ?? ""
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                if route.segments.isEmpty {
                    Text("起终点为同一车站，按起步价 3 元计费")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    HStack(spacing: 4) {
                        Circle().strokeBorder(.green, lineWidth: 2).frame(width: 8, height: 8)
                        Text(originName).font(.caption.weight(.semibold))
                    }

                    ForEach(route.segments) { seg in
                        if let line = store.network.line(for: seg.lineID) {
                            Text("\(line.name) · \(seg.stops)站")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(line.usesDarkForeground ? Color.black : Color.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(line.color, in: Capsule())
                        }

                        let toName = store.network.station(for: seg.toStationID)?.name ?? ""
                        let isLast = seg.id == route.segments.last?.id
                        HStack(spacing: 4) {
                            Circle()
                                .strokeBorder(isLast ? .red : .primary, lineWidth: 2)
                                .frame(width: 8, height: 8)
                            Text(isLast ? toName : "\(toName)(换乘)")
                                .font(.caption.weight(isLast ? .semibold : .regular))
                                .foregroundStyle(isLast ? .primary : .secondary)
                        }
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
        .background(AppSurface.cardBackground, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    // MARK: - Helpers

    private func syncTextFieldsFromStore() {
        originText = store.network.station(for: store.calcOriginID)?.name ?? ""
        destText = store.network.station(for: store.calcDestID)?.name ?? ""
    }

    private func commitTypedStation(isOrigin: Bool) {
        let raw = (isOrigin ? originText : destText).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else {
            syncTextFieldsFromStore()
            return
        }
        if let first = store.network.searchStations(query: raw, lineID: nil).first {
            let changed = isOrigin ? (store.calcOriginID != first.id) : (store.calcDestID != first.id)
            if isOrigin {
                store.calcOriginID = first.id
            } else {
                store.calcDestID = first.id
            }
            store.calcFareOffset = 0
            if changed {
                store.recordRecentQuery(originID: store.calcOriginID, destID: store.calcDestID)
            }
        }
        syncTextFieldsFromStore()
    }

    private func isCurrentCalcPair(_ a: String, _ b: String) -> Bool {
        let o = store.network.station(for: store.calcOriginID)?.name
        let d = store.network.station(for: store.calcDestID)?.name
        return (o == a && d == b) || (o == b && d == a)
    }
}

#Preview {
    ContentView()
        .environment(CommuteStore())
}
