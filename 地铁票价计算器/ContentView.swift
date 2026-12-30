import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

private enum MetroAppTab: Hashable, CaseIterable {
    case passHome
    case fareCalculator
    case metroMap
    case fleet

    var title: String {
        switch self {
        case .passHome: "首页"
        case .fareCalculator: "票价"
        case .metroMap: "线路图"
        case .fleet: "车辆"
        }
    }

    var icon: String {
        switch self {
        case .passHome: "ticket"
        case .fareCalculator: "yensign.circle"
        case .metroMap: "map"
        case .fleet: "tram"
        }
    }
}

struct ContentView: View {
    @Environment(CommuteStore.self) private var store
    @State private var selection: MetroAppTab
    @State private var showingSettings = false
    @State private var showingPolicy = false
    @Namespace private var navNamespace

    init() {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-tab-fare") {
            _selection = State(initialValue: .fareCalculator)
        } else if args.contains("-tab-map") {
            _selection = State(initialValue: .metroMap)
        } else if args.contains("-tab-fleet") || args.contains("-tab-fleet-records") {
            _selection = State(initialValue: .fleet)
        } else {
            _selection = State(initialValue: .passHome)
        }
        if args.contains("-open-settings") {
            _showingSettings = State(initialValue: true)
        }
        #else
        _selection = State(initialValue: .passHome)
        #endif
    }

    var body: some View {
        ThemedScopeView { theme in
            flatTabs(theme: theme)
        }
        .sheet(isPresented: $showingSettings) {
            ThemedScopeView { _ in
                NavigationStack {
                    SettingsView(onClose: { showingSettings = false })
                }
                .onAppear {
                    AppAppearanceManager.apply(store.preferences.colorScheme)
                }
            }
        }
        .sheet(isPresented: $showingPolicy) {
            ThemedScopeView { _ in
                PolicySheetView()
                    .onAppear {
                        AppAppearanceManager.apply(store.preferences.colorScheme)
                    }
            }
        }
        .onAppear {
            AppAppearanceManager.apply(store.preferences.colorScheme)
        }
        .onChange(of: store.preferences.colorScheme) { _, mode in
            AppAppearanceManager.apply(mode)
        }
        .onChange(of: showingSettings) { _, _ in
            DispatchQueue.main.async {
                AppAppearanceManager.apply(store.preferences.colorScheme)
            }
        }
        .onChange(of: showingPolicy) { _, _ in
            DispatchQueue.main.async {
                AppAppearanceManager.apply(store.preferences.colorScheme)
            }
        }
        .onChange(of: selection) { _, _ in
            if !AppHaptics.didRecentlyScrub {
                AppHaptics.tabSwitch()
            }
        }
    }

    // MARK: - Apple Native TabView (Liquid Glass)

    private var appleTabs: some View {
        TabView(selection: $selection) {
            Tab("首页", systemImage: "ticket", value: MetroAppTab.passHome) {
                PassHomeTabView(
                    openSettings: { showingSettings = true },
                    openPolicy: { showingPolicy = true },
                    switchTab: { selection = $0 }
                )
            }

            Tab("票价", systemImage: "yensign.circle", value: MetroAppTab.fareCalculator) {
                FareCalculatorTabView(
                    openSettings: { showingSettings = true },
                    openPolicy: { showingPolicy = true }
                )
            }

            Tab("线路图", systemImage: "map", value: MetroAppTab.metroMap) {
                MetroMapTabView(
                    openSettings: { showingSettings = true }
                )
            }

            Tab("车辆", systemImage: "tram", value: MetroAppTab.fleet) {
                TrainCheckInTabView(
                    openSettings: { showingSettings = true }
                )
            }
        }
        #if canImport(UIKit)
        .background(AppleTabBarScrubHapticsHook(tabCount: MetroAppTab.allCases.count))
        #endif
    }

    // MARK: - Google Material 3 & Editorial Flat Tabs (Zero Liquid Glass)

    private func flatTabs(theme: AppTheme) -> some View {
        GeometryReader { rootProxy in
            let rawBottom = rootProxy.safeAreaInsets.bottom
            let bottomLift: CGFloat = rawBottom > 0 ? max(12, min(18, rawBottom * 0.45)) : 8

            VStack(spacing: 0) {
                ZStack {
                    tabRoot(.passHome) {
                        PassHomeTabView(
                            openSettings: { showingSettings = true },
                            openPolicy: { showingPolicy = true },
                            switchTab: { selection = $0 }
                        )
                    }
                    tabRoot(.fareCalculator) {
                        FareCalculatorTabView(
                            openSettings: { showingSettings = true },
                            openPolicy: { showingPolicy = true }
                        )
                    }
                    tabRoot(.metroMap) {
                        MetroMapTabView(
                            openSettings: { showingSettings = true }
                        )
                    }
                    tabRoot(.fleet) {
                        TrainCheckInTabView(
                            openSettings: { showingSettings = true }
                        )
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()

                MetroMaterialNavigationBar(
                    selection: $selection,
                    theme: theme,
                    bottomLift: bottomLift
                )
            }
            .ignoresSafeArea(.container, edges: .bottom)
            .themedPageBackground(theme)
        }
    }

    private func tabRoot<Content: View>(
        _ tab: MetroAppTab,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let isActive = selection == tab
        return content()
            .opacity(isActive ? 1 : 0)
            .allowsHitTesting(isActive)
            .accessibilityHidden(!isActive)
            .zIndex(isActive ? 1 : 0)
            .animation(nil, value: selection)
    }
}

// MARK: - Page 1: Home Tab (Purchased Pass Info + Register Ride Button)

private struct PassHomeTabView: View {
    @Environment(CommuteStore.self) private var store
    @Environment(\.appTheme) private var theme

    let openSettings: () -> Void
    let openPolicy: () -> Void
    let switchTab: (MetroAppTab) -> Void

    @State private var showingPassSetup = false
    @State private var showingArchiveSheet = false
    @State private var selectedArchivedPass: ArchivedMetroPass? = nil
    @State private var path: [PassHomeRoute] = []
    @State private var toastMessage = ""
    @State private var toastAt: Date? = nil

    private enum PassHomeRoute: Hashable {
        case rideLog
        case plannerOverview
        case backupSync
        case metroMap
    }

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                if theme.isFlatChrome {
                    FlatTopHeaderBar(title: "申通工具箱") {
                        FlatTopIconButton(icon: "externaldrive", label: "备份与同步") {
                            path.append(.backupSync)
                        }
                        FlatTopIconButton(icon: "gearshape", label: "外观与设置") {
                            openSettings()
                        }
                    }
                }

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        passInfoCard

                        ThemedPrimaryButton(
                            title: "登记乘车信息",
                            icon: "plus.circle.fill",
                            height: 38
                        ) {
                            AppHaptics.primaryAction()
                            path.append(.rideLog)
                        }

                        if !store.rideLogs.isEmpty {
                            recentRidesPreviewCard
                        }

                        archivedPassesSection

                        toolboxFootprintCard

                        prePurchaseShortcutCard
                    }
                    .frame(maxWidth: 680)
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 28)
                    .frame(maxWidth: .infinity)
                }
            }
            .themedPageBackground(theme)
            .navigationTitle("申通工具箱")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.large)
            .toolbar(theme.isFlatChrome ? .hidden : .visible, for: .navigationBar)
            #endif
            .toolbar {
                if theme.isApple {
                    ToolbarItemGroup(placement: .primaryAction) {
                        Button {
                            AppHaptics.lightTap()
                            path.append(.backupSync)
                        } label: {
                            Label("备份与同步", systemImage: "externaldrive")
                        }

                        Button {
                            AppHaptics.lightTap()
                            openSettings()
                        } label: {
                            Label("外观与设置", systemImage: "gearshape")
                        }
                    }
                }
            }
            .navigationDestination(for: PassHomeRoute.self) { route in
                switch route {
                case .rideLog:
                    PassRideLogView()
                case .plannerOverview:
                    PassPlannerView()
                case .backupSync:
                    BackupSyncView()
                case .metroMap:
                    MetroMapCheckInView(isEmbeddedInTab: false)
                }
            }
            .onAppear {
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("-open-ride-log") && path.isEmpty {
                    path.append(.rideLog)
                }
                #endif
            }
            .sheet(isPresented: $showingPassSetup) {
                ThemedScopeView { _ in
                    PurchasedPassSetupSheet()
                }
            }
            .sheet(isPresented: $showingArchiveSheet) {
                ThemedScopeView { _ in
                    ArchiveCurrentPassSheet()
                }
            }
            .sheet(item: $selectedArchivedPass) { archived in
                ThemedScopeView { _ in
                    ArchivedPassDetailSheet(passID: archived.id)
                }
            }
            .overlay(alignment: .top) {
                if toastAt != nil {
                    Label(toastMessage, systemImage: "checkmark.circle.fill")
                        .font(theme.textFont(.footnote, weight: .semibold))
                        .themedToastBadge(theme)
                        .allowsHitTesting(false)
                        .padding(.top, theme.isFlatChrome ? 64 : 10)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(.snappy(duration: 0.24), value: toastAt)
            .task(id: toastAt) {
                guard let toastAt else { return }
                try? await Task.sleep(for: .seconds(2.0))
                if !Task.isCancelled && self.toastAt == toastAt {
                    self.toastAt = nil
                }
            }
        }
    }

    private var passInfoCard: some View {
        let pass = store.purchasedPass
        let summary = store.purchasedPassSummary()
        let statusColor: Color = pass.isExpired() ? .red : (pass.isRegistered ? .green : .orange)
        let normalDisplayTotal = summary.hasBusTransfers ? summary.normalTotalWithBus : summary.normalMetroTotal

        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .center, spacing: 8) {
                    HStack(spacing: 6) {
                        HStack(spacing: 5) {
                            Image(systemName: "ticket.fill")
                                .font(.caption.weight(.bold))
                            Text(pass.isRegistered ? "\(pass.totalRides)次卡" : "电子计次票")
                                .font(theme.textFont(.caption, weight: .semibold))
                        }
                        .foregroundStyle(theme.onPrimaryContainer)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            theme.primaryContainer,
                            in: RoundedRectangle(cornerRadius: theme.pillCornerRadius, style: .continuous)
                        )

                        HStack(spacing: 5) {
                            RelayIndicatorLamp(
                                isLit: pass.isRegistered && !pass.isExpired(),
                                color: statusColor,
                                size: 7,
                                pulse: pass.isRegistered && !pass.isExpired() && pass.daysUntilActivation() == 0
                            )
                            Text(pass.statusText())
                                .font(theme.textFont(.caption2, weight: .bold))
                                .foregroundStyle(statusColor)
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3.5)
                        .background(
                            statusColor.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: theme.pillCornerRadius, style: .continuous)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: theme.pillCornerRadius, style: .continuous)
                                .strokeBorder(statusColor.opacity(0.55), lineWidth: 0.9)
                        }
                    }

                    Spacer(minLength: 6)

                    HStack(spacing: 6) {
                        if pass.isRegistered || !store.rideLogs.isEmpty {
                            ThemedSmallPillButton(
                                title: "留存",
                                icon: "archivebox"
                            ) {
                                AppHaptics.lightTap()
                                showingArchiveSheet = true
                            }
                        }

                        ThemedSmallPillButton(
                            title: pass.isRegistered ? "编辑" : "录入次卡",
                            icon: "pencil"
                        ) {
                            AppHaptics.lightTap()
                            showingPassSetup = true
                        }
                    }
                }

                Text("已购次卡信息登记")
                    .font(theme.displayFont(size: 20, weight: .bold))
                    .foregroundStyle(.primary)
                    .padding(.top, 2)

                Text(pass.isRegistered
                     ? "激活日 \(shortDate(pass.activationDate)) · 有效期至 \(shortDate(pass.expirationDate))"
                     : "点右侧「录入次卡」填写次卡次数、花费与激活日期")
                    .font(theme.textFont(.footnote))
                    .foregroundStyle(theme.supportingText)
                    .multilineTextAlignment(.leading)
            }

            if pass.isExpired() || (pass.isRegistered && summary.remainingRides == 0) {
                HStack(spacing: 10) {
                    Image(systemName: pass.isExpired() ? "clock.badge.exclamationmark.fill" : "checkmark.seal.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(pass.isExpired() ? .orange : .green)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(pass.isExpired() ? "本次次卡已到期，可归档留存纪念卡" : "本次次卡次数已全部用完")
                            .font(theme.textFont(.caption, weight: .semibold))
                            .foregroundStyle(.primary)
                        Text("保留到达过的站点、乘坐线路与省钱账单，随时回顾")
                            .font(theme.textFont(.caption2))
                            .foregroundStyle(theme.supportingText)
                    }

                    Spacer(minLength: 4)

                    Button {
                        AppHaptics.primaryAction()
                        showingArchiveSheet = true
                    } label: {
                        Text("归档留存")
                            .font(theme.textFont(.caption, weight: .semibold))
                            .foregroundStyle(theme.onPrimary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                theme.primary,
                                in: RoundedRectangle(cornerRadius: theme.pillCornerRadius, style: .continuous)
                            )
                    }
                    .buttonStyle(ThemedPressStyle())
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    (pass.isExpired() ? Color.orange : Color.green).opacity(0.11),
                    in: RoundedRectangle(cornerRadius: theme.innerControlCornerRadius, style: .continuous)
                )
            }

            // 4 Core Metrics Grid
            passMetricsGrid(pass: pass, summary: summary, normalDisplayTotal: normalDisplayTotal)

            // Break-even Progress Bar (Siemens Relay Horizontal Track Bar with Pill Windows)
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text(summary.isBrokenEven ? "已回本并省下" : "回本进度")
                        .font(theme.textFont(.caption, weight: .semibold))
                        .foregroundStyle(summary.isBrokenEven ? .green : theme.supportingText)
                    Spacer()
                    if summary.isBrokenEven {
                        Text("净省 ¥\(String(format: "%.1f", summary.netSavingsVsPass))")
                            .font(theme.textFont(.caption, weight: .bold, monospacedDigits: true))
                            .foregroundStyle(.green)
                    } else {
                        Text("\(Int(round(summary.breakEvenProgress * 100)))% · 还差 ¥\(String(format: "%.1f", max(0, -summary.netSavingsVsPass)))")
                            .font(theme.textFont(.caption, weight: .medium, monospacedDigits: true))
                            .foregroundStyle(.primary)
                    }
                }

                RelayTrackProgressBar(
                    progress: summary.breakEvenProgress,
                    fillColor: summary.isBrokenEven ? Color(hex: 0x229954) : theme.lampColor,
                    slots: 8
                )
                .animation(.snappy(duration: 0.3), value: summary.breakEvenProgress)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .themedInnerContainer(theme)

            Button {
                AppHaptics.lightTap()
                openPolicy()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "info.circle")
                        .font(.caption2)
                    Text("自动按满 90 元 9 折与 120 分钟前后公交换乘 -¥1 核算")
                        .font(theme.textFont(.caption2))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text("规则")
                        .font(theme.textFont(.caption2, weight: .semibold))
                        .foregroundStyle(theme.primary)
                }
                .foregroundStyle(theme.supportingText)
            }
            .buttonStyle(.plain)
        }
        .padding(18)
        .themedCard(theme)
    }

    private func passMetricsGrid(
        pass: PurchasedMetroPass,
        summary: PurchasedPassUsageSummary,
        normalDisplayTotal: Double
    ) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
            ThemedMetricTile(
                title: "剩余可用天数",
                value: "\(summary.remainingDays) 天",
                subtitle: pass.daysUntilActivation() > 0
                    ? "\(pass.daysUntilActivation())天后激活"
                    : "共 \(summary.validDays) 个自然日",
                tint: summary.remainingDays <= 5 ? .orange : .blue
            )

            ThemedMetricTile(
                title: "剩余可用次数",
                value: "\(summary.remainingRides) / \(summary.totalRides) 次",
                subtitle: "已登记乘车 \(summary.usedRides) 次",
                tint: summary.remainingRides == 0 ? .orange : .green
            )

            ThemedMetricTile(
                title: "次卡乘车花费",
                value: "¥\(CommuteStore.formatYuan(summary.passTotalWithBus))",
                subtitle: summary.hasBusTransfers
                    ? "次卡 ¥\(CommuteStore.formatYuan(summary.passPrice)) + 公交 ¥\(CommuteStore.formatYuan(summary.passBusCashCost))"
                    : "次卡 ¥\(CommuteStore.formatYuan(summary.passPrice)) · 公交 ¥0",
                tint: .purple
            )

            ThemedMetricTile(
                title: "已乘正常刷卡价",
                value: "¥\(String(format: "%.1f", normalDisplayTotal))",
                subtitle: summary.usedRides == 0
                    ? "登记行程后自动核算"
                    : (summary.isBrokenEven
                       ? "已回本，净省 ¥\(String(format: "%.1f", summary.netSavingsVsPass))"
                       : "距回本还差 ¥\(String(format: "%.1f", max(0, -summary.netSavingsVsPass)))"),
                tint: theme.primary
            )
        }
    }

    private var recentRidesPreviewCard: some View {
        let summary = store.purchasedPassSummary()
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("最近乘车记录", systemImage: "clock.arrow.circlepath")
                    .font(theme.textFont(.subheadline, weight: .semibold))
                Spacer()
                Button {
                    AppHaptics.lightTap()
                    path.append(.rideLog)
                } label: {
                    HStack(spacing: 3) {
                        Text("查看与编辑全部（\(store.rideLogs.count)）")
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.bold))
                    }
                    .font(theme.textFont(.caption, weight: .medium))
                    .foregroundStyle(theme.primary)
                }
            }

            if let latest = store.rideLogs.first {
                HStack(spacing: 8) {
                    Button {
                        let added = store.quickRepeatRide(latest, reverse: false)
                        AppHaptics.success()
                        showToast("已快记：\(added.originName) → \(added.destName)")
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.clockwise")
                                .font(.caption2.weight(.bold))
                            Text("同路线 +1")
                                .font(theme.textFont(.caption, weight: .semibold))
                        }
                        .foregroundStyle(theme.onPrimaryContainer)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(
                            theme.primaryContainer,
                            in: RoundedRectangle(cornerRadius: 3, style: .continuous)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .strokeBorder(theme.panelFrame.opacity(0.8), lineWidth: 1)
                        }
                    }
                    .buttonStyle(ThemedPressStyle())

                    Button {
                        let added = store.quickRepeatRide(latest, reverse: true)
                        AppHaptics.success()
                        showToast("已记返程：\(added.originName) → \(added.destName)")
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.left.arrow.right")
                                .font(.caption2.weight(.bold))
                            Text("记返程 +1")
                                .font(theme.textFont(.caption, weight: .semibold))
                        }
                        .foregroundStyle(theme.primary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .themedInnerContainer(theme, cornerRadius: 3)
                    }
                    .buttonStyle(ThemedPressStyle())
                }
            }

            VStack(spacing: 8) {
                ForEach(store.rideLogs.prefix(3)) { ride in
                    let normalMetro = summary.perRideNormalMetro[ride.id] ?? Double(ride.singleFare)
                    Button {
                        AppHaptics.lightTap()
                        path.append(.rideLog)
                    } label: {
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text("\(ride.originName) → \(ride.destName)")
                                        .font(theme.textFont(.subheadline, weight: .medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    if let badge = ride.busTransferBadge {
                                        let amberInk = Color.dynamic(light: 0xA84B08, dark: 0xF5A45B)
                                        Text(badge)
                                            .font(theme.textFont(.caption2, weight: .semibold))
                                            .foregroundStyle(amberInk)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(amberInk.opacity(0.13), in: RoundedRectangle(cornerRadius: 3, style: .continuous))
                                            .overlay {
                                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                                    .strokeBorder(amberInk.opacity(0.45), lineWidth: 0.75)
                                            }
                                    }
                                }
                                Text("\(shortDate(ride.date)) · 原价 ¥\(ride.singleFare)")
                                    .font(theme.textFont(.caption2, monospacedDigits: true))
                                    .foregroundStyle(theme.supportingText)
                            }
                            Spacer()
                            Text("刷卡 ¥\(String(format: "%.1f", normalMetro))")
                                .font(theme.textFont(.caption, weight: .semibold, monospacedDigits: true))
                                .foregroundStyle(theme.primary)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .themedInnerContainer(theme)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(16)
        .themedCard(theme)
    }

    private var archivedPassesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("次卡到期留存", systemImage: "archivebox.fill")
                    .font(theme.textFont(.subheadline, weight: .semibold))
                if !store.archivedPasses.isEmpty {
                    Text("\(store.archivedPasses.count) 张")
                        .font(theme.textFont(.caption2, weight: .semibold, monospacedDigits: true))
                        .foregroundStyle(theme.onPrimaryContainer)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(theme.primaryContainer, in: RoundedRectangle(cornerRadius: 3, style: .continuous))
                }
                Spacer()
                if store.purchasedPass.isRegistered || !store.rideLogs.isEmpty {
                    Button {
                        AppHaptics.lightTap()
                        showingArchiveSheet = true
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "plus")
                                .font(.caption2.weight(.bold))
                            Text("留存当前卡")
                        }
                        .font(theme.textFont(.caption, weight: .medium))
                        .foregroundStyle(theme.primary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 2)

            if store.archivedPasses.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "ticket.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(theme.onPrimaryContainer)
                            .frame(width: 34, height: 34)
                            .background(
                                theme.primaryContainer,
                                in: RoundedRectangle(cornerRadius: theme.isEditorial ? 9 : 10, style: .continuous)
                            )

                        VStack(alignment: .leading, spacing: 3) {
                            Text("次卡到期后可留存为足迹纪念卡")
                                .font(theme.textFont(.subheadline, weight: .semibold))
                                .foregroundStyle(.primary)
                            Text("源自每次登记的乘车记录（可编辑实际乘坐线路与经停站），留存该期到访站点、线路与账单。")
                                .font(theme.textFont(.caption))
                                .foregroundStyle(theme.supportingText)
                        }
                    }

                    HStack(spacing: 8) {
                        Button {
                            AppHaptics.lightTap()
                            path.append(.rideLog)
                        } label: {
                            Label("登记与编辑乘车记录", systemImage: "list.bullet.rectangle")
                                .font(theme.textFont(.caption, weight: .semibold))
                                .foregroundStyle(theme.primary)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 7)
                                .themedInnerContainer(theme, cornerRadius: theme.pillCornerRadius)
                        }
                        .buttonStyle(.plain)

                        if store.purchasedPass.isRegistered || !store.rideLogs.isEmpty {
                            Button {
                                AppHaptics.lightTap()
                                showingArchiveSheet = true
                            } label: {
                                Label("归档当前次卡", systemImage: "archivebox")
                                    .font(theme.textFont(.caption, weight: .semibold))
                                    .foregroundStyle(theme.onPrimary)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 7)
                                    .background(
                                        theme.primary,
                                        in: RoundedRectangle(cornerRadius: theme.pillCornerRadius, style: .continuous)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(14)
                .themedCard(theme, cornerRadius: theme.isEditorial ? 14 : 18)
            } else {
                VStack(spacing: 12) {
                    ForEach(store.archivedPasses) { archived in
                        ArchivedPassCardView(pass: archived) {
                            selectedArchivedPass = archived
                        }
                    }
                }
            }
        }
    }

    private var toolboxFootprintCard: some View {
        let mapNet = MetroFullMapNetwork.shared
        let checkedSet = Set(store.checkedInSegments)
        let totalSegments = mapNet.allSegments.count
        var visitedStationIDs: Set<Int> = []
        for key in checkedSet {
            if let seg = mapNet.segmentByKey[key] {
                visitedStationIDs.insert(seg.fromID)
                visitedStationIDs.insert(seg.toID)
            }
        }
        let visitedStations = visitedStationIDs.count
        let checkedTrains = store.trainCheckIns.count
        let checkedModels = Set(store.trainCheckIns.map(\.modelCode)).count

        return VStack(alignment: .leading, spacing: 10) {
            Label("全路网与车辆足迹", systemImage: "sparkles")
                .font(theme.textFont(.subheadline, weight: .semibold))
                .padding(.horizontal, 2)

            HStack(spacing: 10) {
                Button {
                    AppHaptics.selection()
                    switchTab(.metroMap)
                } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 6) {
                            RelayIndicatorLamp(isLit: !checkedSet.isEmpty, color: theme.lampColor, size: 7)
                            Text("全路网打卡")
                                .font(theme.textFont(.caption, weight: .semibold))
                                .foregroundStyle(.primary)
                            Spacer(minLength: 2)
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(theme.supportingText.opacity(0.65))
                        }
                        Text("\(checkedSet.count) / \(totalSegments) 段")
                            .font(theme.displayFont(size: 18, weight: .bold))
                            .foregroundStyle(.primary)
                            .monospacedDigit()
                        Text("已覆盖 \(visitedStations) 站 · 24 条线路")
                            .font(theme.textFont(.caption2))
                            .foregroundStyle(theme.supportingText)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .themedCard(theme)
                    .contentShape(Rectangle())
                }
                .buttonStyle(ThemedPressStyle())

                Button {
                    AppHaptics.selection()
                    switchTab(.fleet)
                } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 6) {
                            RelayIndicatorLamp(isLit: checkedTrains > 0, color: Color(hex: 0x1E874B), size: 7)
                            Text("车辆打卡")
                                .font(theme.textFont(.caption, weight: .semibold))
                                .foregroundStyle(.primary)
                            Spacer(minLength: 2)
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(theme.supportingText.opacity(0.65))
                        }
                        Text("\(checkedTrains) 列")
                            .font(theme.displayFont(size: 18, weight: .bold))
                            .foregroundStyle(.primary)
                            .monospacedDigit()
                        Text("已集齐 \(checkedModels) 种在役车型")
                            .font(theme.textFont(.caption2))
                            .foregroundStyle(theme.supportingText)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .themedCard(theme)
                    .contentShape(Rectangle())
                }
                .buttonStyle(ThemedPressStyle())
            }
        }
    }

    private var prePurchaseShortcutCard: some View {
        Button {
            AppHaptics.lightTap()
            path.append(.plannerOverview)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "chart.xyaxis.line")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.onPrimaryContainer)
                    .frame(width: 34, height: 34)
                    .background(
                        theme.primaryContainer,
                        in: RoundedRectangle(cornerRadius: 3, style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .strokeBorder(theme.panelFrame.opacity(0.65), lineWidth: 0.9)
                    }

                VStack(alignment: .leading, spacing: 2) {
                    Text("2026 四档次卡购前对比")
                        .font(theme.textFont(.subheadline, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text("35 / 45 / 60 / 90 次卡与不买卡总花费对比")
                        .font(theme.textFont(.caption))
                        .foregroundStyle(theme.supportingText)
                        .lineLimit(1)
                }

                Spacer(minLength: 6)

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(theme.supportingText.opacity(0.7))
            }
            .padding(14)
            .themedCard(theme)
            .contentShape(Rectangle())
        }
        .buttonStyle(ThemedPressStyle())
    }

    private func shortDate(_ date: Date) -> String {
        date.formatted(.dateTime.month().day().locale(Locale(identifier: "zh_CN")))
    }

    private func showToast(_ message: String) {
        toastMessage = message
        toastAt = .now
    }
}

// MARK: - Page 2: Standalone Fare Calculator Tab

private struct FareCalculatorTabView: View {
    @Environment(CommuteStore.self) private var store
    @Environment(\.appTheme) private var theme

    let openSettings: () -> Void
    let openPolicy: () -> Void

    @State private var pickerTarget: CalcPickerTarget?
    @State private var path: [CalcRoute] = []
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

    private enum CalcRoute: Hashable {
        case plannerOverview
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
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                if theme.isFlatChrome {
                    FlatTopHeaderBar(title: "票价计算器") {
                        FlatTopIconButton(icon: "externaldrive", label: "备份与同步") {
                            path.append(.backupSync)
                        }
                        FlatTopIconButton(icon: "gearshape", label: "外观与设置") {
                            openSettings()
                        }
                    }
                }

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        fareCalculatorSection
                    }
                    .frame(maxWidth: 680)
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 28)
                    .frame(maxWidth: .infinity)
                }
            }
            .themedPageBackground(theme)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("票价计算器")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.large)
            .toolbar(theme.isFlatChrome ? .hidden : .visible, for: .navigationBar)
            #endif
            .toolbar {
                if theme.isApple {
                    ToolbarItemGroup(placement: .primaryAction) {
                        Button {
                            AppHaptics.lightTap()
                            path.append(.backupSync)
                        } label: {
                            Label("备份与同步", systemImage: "externaldrive")
                        }

                        Button {
                            AppHaptics.lightTap()
                            openSettings()
                        } label: {
                            Label("外观与设置", systemImage: "gearshape")
                        }
                    }
                }
            }
            .navigationDestination(for: CalcRoute.self) { route in
                switch route {
                case .plannerOverview:
                    PassPlannerView()
                case .backupSync:
                    BackupSyncView()
                }
            }
            .sheet(item: $pickerTarget) { target in
                ThemedScopeView { _ in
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

    private var fareCalculatorSection: some View {
        let route = store.calcRoute
        let effFare = store.calcEffectiveFare

        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("全网首末站查询", systemImage: "tram.circle.fill")
                    .font(theme.textFont(.headline, weight: .bold))
                Spacer()
                Text("19 条线 · 415 站")
                    .font(theme.textFont(.caption))
                    .foregroundStyle(theme.supportingText)
            }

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

                ThemedCircleIconButton(systemImage: "arrow.up.arrow.down", size: 38) {
                    AppHaptics.selection()
                    focusedField = nil
                    withAnimation(.snappy(duration: 0.24)) {
                        store.swapCalcStations()
                    }
                    store.recordRecentQuery(originID: store.calcOriginID, destID: store.calcDestID, fareOffset: store.calcFareOffset)
                }
                .accessibilityLabel("互换首末站")
            }

            // Popular Shanghai Routes Quick Pills
            ScrollView(.horizontal, showsIndicators: false) {
                popularRoutePills
            }

            if !store.recentQueries.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Label("近期查票（本机已保存）", systemImage: "clock.arrow.circlepath")
                            .font(theme.textFont(.caption2, weight: .semibold))
                            .foregroundStyle(theme.supportingText)
                        Spacer()
                        Button("备份同步") {
                            AppHaptics.lightTap()
                            path.append(.backupSync)
                        }
                        .font(theme.textFont(.caption2, weight: .medium))
                        .foregroundStyle(theme.primary)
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
                                        .font(theme.textFont(.caption2, weight: .medium))
                                        .foregroundStyle(.primary)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(
                                            theme.surfaceContainer,
                                            in: RoundedRectangle(cornerRadius: theme.pillCornerRadius, style: .continuous)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }

            if let route {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("2026 新单程票价")
                                .font(theme.textFont(.caption))
                                .foregroundStyle(theme.supportingText)
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text("¥\(effFare)")
                                    .font(theme.displayFont(size: 36, weight: .bold))
                                    .foregroundStyle(theme.primary)
                                    .contentTransition(.numericText())
                                    .animation(.spring(response: 0.32, dampingFraction: 0.84), value: effFare)

                                let diff = effFare - route.fareOld
                                Text(diff > 0 ? "旧票价 ¥\(route.fareOld) · +\(diff)元" : (diff < 0 ? "旧票价 ¥\(route.fareOld) · \(diff)元" : "与旧票价持平"))
                                    .font(theme.textFont(.caption, weight: .medium, monospacedDigits: true))
                                    .foregroundStyle(diff > 0 ? .red : theme.supportingText)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(theme.card, in: RoundedRectangle(cornerRadius: theme.pillCornerRadius, style: .continuous))
                            }
                        }

                        Spacer()

                        VStack(alignment: .trailing, spacing: 5) {
                            Text("边界校准")
                                .font(theme.textFont(.caption2))
                                .foregroundStyle(theme.supportingText)
                            HStack(spacing: 6) {
                                ThemedCircleIconButton(systemImage: "minus", size: 30, disabled: effFare <= 3) {
                                    if effFare > 3 {
                                        AppHaptics.lightTap()
                                        store.calcFareOffset -= 1
                                    }
                                }

                                if store.calcFareOffset != 0 {
                                    ThemedSmallPillButton(title: "重置") {
                                        AppHaptics.lightTap()
                                        store.calcFareOffset = 0
                                    }
                                }

                                ThemedCircleIconButton(systemImage: "plus", size: 30, disabled: effFare >= 20) {
                                    if effFare < 20 {
                                        AppHaptics.lightTap()
                                        store.calcFareOffset += 1
                                    }
                                }
                            }
                        }
                    }

                    routeSchematicView(route: route)

                    HStack(spacing: 14) {
                        Label("\(String(format: "%.1f", route.distanceKm)) km", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                        Label("共 \(route.stops) 站", systemImage: "tram")
                        Label("换乘 \(route.transferCount) 次", systemImage: "arrow.triangle.swap")
                    }
                    .font(theme.textFont(.caption, monospacedDigits: true))
                    .foregroundStyle(theme.supportingText)

                    let quickEval = store.evaluate(rides: 44, fare: Double(effFare))
                    let quickSave = quickEval.savingsVsRegular
                    HStack(spacing: 8) {
                        Text(
                            quickSave > 0.5
                                ? "按月 44 次参考：常规 ¥\(CommuteStore.formatYuan(quickEval.regularPlan.total)) → \(quickEval.bestPlan.shortTitle) ¥\(CommuteStore.formatYuan(quickEval.bestPlan.total))"
                                : "按月 44 次参考：直接刷卡满 90 元 9 折（¥\(CommuteStore.formatYuan(quickEval.regularPlan.total))）更划算"
                        )
                        .font(theme.textFont(.caption2))
                        .foregroundStyle(theme.supportingText)
                        .lineLimit(2)

                        Spacer(minLength: 4)

                        if quickSave > 0.5 {
                            Text("月省 ¥\(CommuteStore.formatYuan(quickSave))")
                                .font(theme.textFont(.caption, weight: .bold, monospacedDigits: true))
                                .foregroundStyle(.green)
                                .contentTransition(.numericText())
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(theme.card, in: RoundedRectangle(cornerRadius: 3, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .strokeBorder(theme.outlineVariant, lineWidth: 0.9)
                    }

                    ThemedPrimaryButton(
                        title: "用此起止站测算次卡与不买卡对比",
                        icon: "ticket.fill",
                        height: 36
                    ) {
                        AppHaptics.primaryAction()
                        store.applyCalcRouteToPassPlanner()
                        path.append(.plannerOverview)
                    }
                }
                .padding(14)
                .themedInnerContainer(theme, cornerRadius: theme.isEditorial ? 12 : 16)
            }
        }
        .padding(18)
        .themedCard(theme)
    }

    private var popularRoutePills: some View {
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
                .font(theme.textFont(.caption, weight: isCurrent ? .bold : .medium))
                .foregroundStyle(isCurrent ? theme.onPrimary : .primary)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(
                    isCurrent ? theme.primary : theme.surfaceContainer,
                    in: RoundedRectangle(cornerRadius: 3, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .strokeBorder(isCurrent ? theme.panelFrame : theme.outlineVariant, lineWidth: isCurrent ? 1.2 : 0.9)
                }
            }
        }
        .padding(.vertical, 2)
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
                    .font(theme.textFont(.caption))
                    .foregroundStyle(theme.supportingText)
                    .frame(width: 42, alignment: .leading)

                TextField(placeholder, text: text)
                    .font(theme.textFont(.body, weight: .semibold))
                    .focused($focusedField, equals: focus)
                    .submitLabel(.done)
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
                    .autocorrectionDisabled()
                    .onSubmit {
                        commitTypedStation(isOrigin: focus == .origin)
                    }

                ThemedSmallPillButton(
                    title: "选站",
                    icon: "line.3.horizontal.decrease.circle",
                    action: onPickSheet
                )
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .themedInnerContainer(theme)

            if !suggestions.isEmpty {
                VStack(spacing: 0) {
                    ForEach(suggestions) { st in
                        Button {
                            onSelectSuggestion(st)
                        } label: {
                            HStack(spacing: 8) {
                                Text(st.name)
                                    .font(theme.textFont(.subheadline, weight: .medium))
                                    .foregroundStyle(.primary)
                                Text(st.initials.uppercased())
                                    .font(theme.textFont(.caption2))
                                    .foregroundStyle(theme.supportingText)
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
                .themedCard(theme, cornerRadius: 12)
            }
        }
    }

    private func routeSchematicView(route: MetroRouteResult) -> some View {
        let originName = store.network.station(for: route.originID)?.name ?? ""
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                if route.segments.isEmpty {
                    Text("起终点为同一车站，按起步价 3 元计费")
                        .font(theme.textFont(.caption))
                        .foregroundStyle(theme.supportingText)
                } else {
                    HStack(spacing: 4) {
                        Circle().strokeBorder(.green, lineWidth: 2).frame(width: 8, height: 8)
                        Text(originName).font(theme.textFont(.caption, weight: .semibold))
                    }

                    ForEach(route.segments) { seg in
                        if let line = store.network.line(for: seg.lineID) {
                            Text("\(line.name) · \(seg.stops)站")
                                .font(theme.textFont(.caption2, weight: .bold))
                                .foregroundStyle(line.usesDarkForeground ? Color.black : Color.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(line.color, in: RoundedRectangle(cornerRadius: 3, style: .continuous))
                        }

                        let toName = store.network.station(for: seg.toStationID)?.name ?? ""
                        let isLast = seg.id == route.segments.last?.id
                        HStack(spacing: 4) {
                            Circle()
                                .strokeBorder(isLast ? .red : .primary, lineWidth: 2)
                                .frame(width: 8, height: 8)
                            Text(isLast ? toName : "\(toName)(换乘)")
                                .font(theme.textFont(.caption, weight: isLast ? .semibold : .regular))
                                .foregroundStyle(isLast ? .primary : theme.supportingText)
                        }
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
        .background(theme.card, in: RoundedRectangle(cornerRadius: 3, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .strokeBorder(theme.outlineVariant, lineWidth: 0.9)
        }
    }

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

// MARK: - Page 3: Standalone Metro Line Map Check-In Tab

private struct MetroMapTabView: View {
    let openSettings: () -> Void
    @State private var path: [MetroMapRoute] = []

    private enum MetroMapRoute: Hashable {
        case backupSync
    }

    var body: some View {
        NavigationStack(path: $path) {
            MetroMapCheckInView(
                isEmbeddedInTab: true,
                openBackup: { path.append(.backupSync) },
                openSettings: openSettings
            )
            .navigationDestination(for: MetroMapRoute.self) { route in
                switch route {
                case .backupSync:
                    BackupSyncView()
                }
            }
        }
    }
}

// MARK: - Page 4: Rolling Stock / Train Number Check-In Tab

private struct TrainCheckInTabView: View {
    let openSettings: () -> Void
    @State private var path: [FleetRoute] = []

    private enum FleetRoute: Hashable {
        case backupSync
    }

    var body: some View {
        NavigationStack(path: $path) {
            TrainCheckInView(
                openBackup: { path.append(.backupSync) },
                openSettings: openSettings
            )
            .navigationDestination(for: FleetRoute.self) { route in
                switch route {
                case .backupSync:
                    BackupSyncView()
                }
            }
        }
    }
}

// MARK: - Flat Flush Relay Console Bottom Bar (Zero Bottom Gap)

private struct MetroMaterialNavigationBar: View {
    @Binding var selection: MetroAppTab
    let theme: AppTheme
    let bottomLift: CGFloat

    @State private var isScrubbing = false
    @State private var didChangeDuringGesture = false
    @Namespace private var bottomBarNS

    private var tabs: [MetroAppTab] { MetroAppTab.allCases }

    var body: some View {
        let totalHeight: CGFloat = 52 + bottomLift

        VStack(spacing: 0) {
            // Crisp flat single-line horizontal separator
            Rectangle()
                .fill(theme.panelFrame)
                .frame(height: 1.5)

            GeometryReader { proxy in
                let count = max(tabs.count, 1)
                let slotWidth = proxy.size.width / CGFloat(count)

                HStack(spacing: 0) {
                    ForEach(Array(tabs.enumerated()), id: \.element) { idx, tab in
                        let active = selection == tab
                        HStack(spacing: 0) {
                            if idx > 0 {
                                Rectangle()
                                    .fill(theme.outlineVariant)
                                    .frame(width: 1)
                            }

                            VStack(spacing: 0) {
                                // Flat top active selection strip (spring-sliding across tabs)
                                ZStack {
                                    Color.clear.frame(height: 2.5)
                                    if active {
                                        Rectangle()
                                            .fill(theme.primary)
                                            .frame(height: 2.5)
                                            .matchedGeometryEffect(id: "relayBottomTopRail", in: bottomBarNS)
                                    }
                                }

                                VStack(spacing: 4) {
                                    Image(systemName: tab.icon)
                                        .font(.system(size: 17, weight: active ? .semibold : .regular))
                                        .symbolVariant(active ? .fill : .none)
                                        .scaleEffect(active ? 1.04 : 1.0)
                                        .foregroundStyle(active ? .primary : theme.supportingText)

                                    HStack(spacing: 4) {
                                        if active {
                                            Rectangle()
                                                .fill(theme.lampColor)
                                                .frame(width: 5, height: 5)
                                                .transition(.scale.combined(with: .opacity))
                                        }
                                        Text(tab.title)
                                            .font(theme.displayFont(size: 11.5, weight: active ? .bold : .regular))
                                            .foregroundStyle(active ? .primary : theme.supportingText)
                                    }
                                }
                                .padding(.top, 8)

                                Spacer(minLength: bottomLift)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background {
                                if active {
                                    theme.card
                                        .matchedGeometryEffect(id: "relayBottomActiveBg", in: bottomBarNS)
                                } else {
                                    theme.navigationBarSurface
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .frame(width: slotWidth, height: proxy.size.height)
                    }
                }
                .animation(.snappy(duration: 0.16), value: selection)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .local)
                        .onChanged { value in
                            let raw = Int(floor(value.location.x / max(slotWidth, 1)))
                            let idx = min(max(0, raw), tabs.count - 1)
                            let target = tabs[idx]

                            if !isScrubbing {
                                AppHaptics.prepareScrub()
                                isScrubbing = true
                                didChangeDuringGesture = false
                            }

                            if selection != target {
                                didChangeDuringGesture = true
                                AppHaptics.scrubTick()
                                selection = target
                            }
                        }
                        .onEnded { value in
                            let raw = Int(floor(value.location.x / max(slotWidth, 1)))
                            let idx = min(max(0, raw), tabs.count - 1)
                            let target = tabs[idx]

                            if !didChangeDuringGesture && selection == target {
                                AppHaptics.lightTap()
                            }
                            isScrubbing = false
                            didChangeDuringGesture = false
                        }
                )
            }
            .frame(height: totalHeight)
        }
        .background(theme.navigationBarSurface)
    }
}

#if canImport(UIKit)
private struct AppleTabBarScrubHapticsHook: UIViewControllerRepresentable {
    let tabCount: Int

    func makeUIViewController(context: Context) -> TabBarScrubController {
        TabBarScrubController(tabCount: tabCount)
    }

    func updateUIViewController(_ uiViewController: TabBarScrubController, context: Context) {
        uiViewController.tabCount = tabCount
        uiViewController.attachIfNeeded()
    }
}

private final class TabBarScrubController: UIViewController, UIGestureRecognizerDelegate {
    var tabCount: Int
    private weak var attachedTabBar: UITabBar?
    private var scrubRecognizer: UIPanGestureRecognizer?
    private var lastIndex: Int?

    init(tabCount: Int) {
        self.tabCount = tabCount
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func didMove(toParent parent: UIViewController?) {
        super.didMove(toParent: parent)
        if parent == nil {
            detach()
        } else {
            attachIfNeeded()
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        attachIfNeeded()
    }

    func attachIfNeeded() {
        let candidateTabBar = tabBarController?.tabBar ?? findTabBar(in: view.window)
        guard let tabBar = candidateTabBar else { return }
        if attachedTabBar === tabBar, scrubRecognizer != nil { return }
        detach()
        let pan = UIPanGestureRecognizer(target: self, action: #selector(handleScrub(_:)))
        pan.cancelsTouchesInView = false
        pan.delaysTouchesBegan = false
        pan.delaysTouchesEnded = false
        pan.delegate = self
        tabBar.addGestureRecognizer(pan)
        attachedTabBar = tabBar
        scrubRecognizer = pan
    }

    private func detach() {
        if let tabBar = attachedTabBar, let pan = scrubRecognizer {
            tabBar.removeGestureRecognizer(pan)
        }
        attachedTabBar = nil
        scrubRecognizer = nil
        lastIndex = nil
    }

    private func findTabBar(in root: UIView?) -> UITabBar? {
        guard let root else { return nil }
        if let tabBar = root as? UITabBar { return tabBar }
        for child in root.subviews {
            if let found = findTabBar(in: child) { return found }
        }
        return nil
    }

    @objc private func handleScrub(_ gesture: UIPanGestureRecognizer) {
        guard let tabBar = attachedTabBar, tabBar.bounds.width > 0 else { return }
        let count = max(tabBar.items?.count ?? tabCount, 1)
        let location = gesture.location(in: tabBar)
        let rawIndex = Int(floor((location.x / tabBar.bounds.width) * CGFloat(count)))
        let index = min(max(0, rawIndex), count - 1)

        switch gesture.state {
        case .began:
            AppHaptics.prepareScrub()
            lastIndex = index
        case .changed:
            if location.y >= -24 && location.y <= tabBar.bounds.height + 24 {
                if let prev = lastIndex, prev != index {
                    AppHaptics.scrubTick()
                }
                lastIndex = index
            }
        case .ended, .cancelled, .failed:
            lastIndex = nil
        default:
            break
        }
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }
}
#endif

#Preview {
    ContentView()
        .environment(CommuteStore())
}
