import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: - Async Off-Main-Thread Train Head Illustration Cache & Flat Console Plate

private final class TrainHeadImageCache: @unchecked Sendable {
    static let shared = TrainHeadImageCache()

    #if canImport(UIKit)
    private let cache = NSCache<NSString, UIImage>()

    func cached(named name: String) -> UIImage? {
        cache.object(forKey: name as NSString)
    }

    func decode(named name: String) -> UIImage? {
        if let hit = cache.object(forKey: name as NSString) { return hit }
        let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "TrainHeads")
            ?? Bundle.main.url(forResource: name, withExtension: "png")
        guard let url, let raw = UIImage(contentsOfFile: url.path) else { return nil }
        let prepared = raw.preparingForDisplay() ?? raw
        cache.setObject(prepared, forKey: name as NSString)
        return prepared
    }
    #elseif canImport(AppKit)
    private let cache = NSCache<NSString, NSImage>()

    func cached(named name: String) -> NSImage? {
        cache.object(forKey: name as NSString)
    }

    func decode(named name: String) -> NSImage? {
        if let hit = cache.object(forKey: name as NSString) { return hit }
        let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "TrainHeads")
            ?? Bundle.main.url(forResource: name, withExtension: "png")
        guard let url, let img = NSImage(contentsOfFile: url.path) else { return nil }
        cache.setObject(img, forKey: name as NSString)
        return img
    }
    #endif
}

private struct TrainHeadPlateView: View {
    @Environment(\.appTheme) private var theme

    let assetName: String?
    let lineColor: Color
    var size: CGFloat = 64
    var showFrame: Bool = true

    #if canImport(UIKit)
    @State private var loadedImage: UIImage? = nil
    #elseif canImport(AppKit)
    @State private var loadedImage: NSImage? = nil
    #endif

    var body: some View {
        let corner: CGFloat = size >= 80 ? 4 : 3
        let inset: CGFloat = size >= 80 ? 6 : (size >= 48 ? 4 : 2)
        let resolvedImage = loadedImage ?? assetName.flatMap { TrainHeadImageCache.shared.cached(named: $0) }

        ZStack(alignment: .bottom) {
            if showFrame {
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .fill(theme.surfaceContainer)
            }

            if let resolvedImage {
                #if canImport(UIKit)
                Image(uiImage: resolvedImage)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .padding(inset)
                    .padding(.bottom, showFrame ? 2 : 0)
                    .transition(.opacity)
                #elseif canImport(AppKit)
                Image(nsImage: resolvedImage)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .padding(inset)
                    .padding(.bottom, showFrame ? 2 : 0)
                    .transition(.opacity)
                #endif
            } else {
                Image(systemName: "tram.fill")
                    .font(.system(size: max(13, size * 0.38), weight: .semibold))
                    .foregroundStyle(lineColor.opacity(assetName == nil ? 1.0 : 0.35))
                    .padding(.bottom, showFrame ? 2 : 0)
            }

            if showFrame {
                Rectangle()
                    .fill(lineColor)
                    .frame(height: size >= 80 ? 3 : 2.5)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .overlay {
            if showFrame {
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .strokeBorder(theme.panelFrame.opacity(0.8), lineWidth: 1.0)
            }
        }
        .task(id: assetName) {
            guard let name = assetName else {
                loadedImage = nil
                return
            }
            if let hit = TrainHeadImageCache.shared.cached(named: name) {
                loadedImage = hit
                return
            }
            let decoded = await Task.detached(priority: .userInitiated) {
                TrainHeadImageCache.shared.decode(named: name)
            }.value
            withAnimation(.easeOut(duration: 0.16)) {
                loadedImage = decoded
            }
        }
    }
}

struct TrainCheckInView: View {
    @Environment(CommuteStore.self) private var store
    @Environment(\.appTheme) private var theme

    var openBackup: (() -> Void)? = nil
    var openSettings: (() -> Void)? = nil

    @State private var searchText: String = ""
    @State private var selectedTab: FleetSubTab = {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-tab-fleet-records") ? .myRecords : .catalog
        #else
        .catalog
        #endif
    }()
    @State private var selectedLineName: String = "11号线"
    @State private var expandedSeriesIDs: Set<String> = ["11A01"]
    @State private var customLineName: String = "11号线"
    @State private var customModelCode: String = ""
    @State private var inspectingRecord: TrainCheckInRecord? = nil
    @State private var toastMessage = ""
    @State private var toastAt: Date? = nil
    @FocusState private var searchFocused: Bool
    @Namespace private var fleetTabNS

    private let fleet = MetroFleetDatabase.shared

    private enum FleetSubTab: String, CaseIterable, Identifiable {
        case catalog
        case myRecords

        var id: Self { self }

        var title: String {
            switch self {
            case .catalog: "车号查询与打卡"
            case .myRecords: "我的车辆足迹"
            }
        }
    }

    private var distinctModelsChecked: Int {
        Set(store.trainCheckIns.map(\.modelCode)).count
    }

    private var distinctLinesChecked: Int {
        Set(store.trainCheckIns.map(\.lineName)).count
    }

    var body: some View {
        VStack(spacing: 0) {
            if theme.isFlatChrome {
                FlatTopHeaderBar(title: "车辆打卡与车型库") {
                    if let openBackup {
                        FlatTopIconButton(icon: "externaldrive", label: "备份与同步") {
                            openBackup()
                        }
                    }
                    if let openSettings {
                        FlatTopIconButton(icon: "gearshape", label: "外观与设置") {
                            openSettings()
                        }
                    }
                }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    fleetSummaryCard

                    instantLookupCard

                    subTabBar

                    if selectedTab == .catalog {
                        if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            lineSelectorBar
                            lineSeriesList
                        } else {
                            searchResultsSection
                        }
                    } else {
                        myTrainRecordsSection
                    }
                }
                .frame(maxWidth: 680)
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 32)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .themedPageBackground(theme)
        .navigationTitle("车辆打卡与车型库")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.large)
        .toolbar(theme.isFlatChrome ? .hidden : .visible, for: .navigationBar)
        #endif
        .toolbar {
            if theme.isApple {
                ToolbarItemGroup(placement: .primaryAction) {
                    if let openBackup {
                        Button {
                            AppHaptics.lightTap()
                            openBackup()
                        } label: {
                            Label("备份与同步", systemImage: "externaldrive")
                        }
                    }
                    if let openSettings {
                        Button {
                            AppHaptics.lightTap()
                            openSettings()
                        } label: {
                            Label("外观与设置", systemImage: "gearshape")
                        }
                    }
                }
            }
        }
        .sheet(item: $inspectingRecord) { record in
            ThemedScopeView { _ in
                TrainDetailSheet(record: record) {
                    showToast("已取消 \(record.trainNumber) 打卡")
                }
            }
        }
        .overlay(alignment: .top) {
            if toastAt != nil {
                Label(toastMessage, systemImage: "checkmark.circle.fill")
                    .font(theme.textFont(.footnote, weight: .semibold))
                    .themedToastBadge(theme)
                    .padding(.top, theme.isFlatChrome ? 64 : 10)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.24), value: toastAt)
        .task(id: toastAt) {
            guard let toastAt else { return }
            try? await Task.sleep(for: .seconds(2.1))
            if !Task.isCancelled && self.toastAt == toastAt {
                self.toastAt = nil
            }
        }
    }

    // MARK: - 1. Fleet Summary Card

    private var fleetSummaryCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("上海轨道交通全网车型图鉴")
                    .font(theme.displayFont(size: 19, weight: .bold))
                Text("支持 1–18/22/浦江/磁浮/机场线/南汇/金山全线车号反查与手动打卡")
                    .font(theme.textFont(.caption))
                    .foregroundStyle(theme.supportingText)
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ThemedMetricTile(
                    title: "已打卡列车",
                    value: "\(store.trainCheckIns.count) 列",
                    subtitle: "全网在役共 \(fleet.totalTrainCount) 列",
                    tint: theme.primary
                )
                ThemedMetricTile(
                    title: "已集齐车型",
                    value: "\(distinctModelsChecked) / \(fleet.allSeries.count) 型",
                    subtitle: "已覆盖 \(distinctLinesChecked) 条线路",
                    tint: .green
                )
            }
        }
        .padding(16)
        .themedCard(theme)
    }

    // MARK: - 2. Instant Train Number Lookup & Quick Check-In Box

    private var instantLookupCard: some View {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let exact = fleet.lookup(trainNumber: query)

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.subheadline)
                    .foregroundStyle(theme.supportingText)

                TextField("查车组号（如 1152）或 5/6 位车厢号", text: $searchText)
                    .font(theme.textFont(.subheadline))
                    .focused($searchFocused)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.characters)
                    #endif
                    .onChange(of: searchText) { _, newValue in
                        if let guessed = guessLineName(from: newValue) {
                            customLineName = guessed
                        }
                    }

                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.subheadline)
                            .foregroundStyle(theme.supportingText)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .themedInnerContainer(theme)

            // Instant exact match card (e.g. 1152 -> 11A01)
            if let match = exact {
                exactMatchHighlightCard(match: match)
            } else if query.isEmpty {
                // Quick example pills
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        Text("试试查：")
                            .font(theme.textFont(.caption2))
                            .foregroundStyle(theme.supportingText)
                        ForEach(["1152", "0201", "01075", "14025", "18012", "JC4001", "T0105"], id: \.self) { sample in
                            Button(sample) {
                                AppHaptics.selection()
                                searchText = sample
                                selectedTab = .catalog
                            }
                            .font(theme.textFont(.caption2, weight: .semibold, monospacedDigits: true))
                            .foregroundStyle(theme.primary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .themedInnerContainer(theme, cornerRadius: theme.pillCornerRadius)
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(14)
        .themedCard(theme)
    }

    private func exactMatchHighlightCard(match: TrainLookupMatch) -> some View {
        let s = match.series
        let existing = store.trainCheckIn(for: match.trainNumber)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                TrainHeadPlateView(
                    assetName: match.headAssetName,
                    lineColor: s.lineColor,
                    size: 72
                )

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(s.lineName)
                            .font(theme.textFont(.caption2, weight: .bold))
                            .foregroundStyle(s.usesDarkForeground ? Color.black : Color.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(s.lineColor, in: RoundedRectangle(cornerRadius: 6, style: .continuous))

                        Text(s.modelCode)
                            .font(theme.textFont(.caption, weight: .bold, monospacedDigits: true))
                            .foregroundStyle(theme.onPrimaryContainer)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(theme.primaryContainer, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }

                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(match.trainNumber)
                            .font(theme.displayFont(size: 24, weight: .bold))
                            .foregroundStyle(.primary)
                        Text("→ \(s.modelCode) 型")
                            .font(theme.textFont(.subheadline, weight: .semibold))
                            .foregroundStyle(s.lineColor)
                    }

                    if let carNo = match.matchedCarriageNumber {
                        Label("已从车厢号 \(carNo) 自动识别车组 \(match.trainNumber)", systemImage: "sparkles")
                            .font(theme.textFont(.caption2, weight: .semibold, monospacedDigits: true))
                            .foregroundStyle(theme.primary)
                    }

                    Text("\(s.formation) · \(s.manufacturer) · 最高 \(s.maxSpeedKmh) km/h")
                        .font(theme.textFont(.caption2))
                        .foregroundStyle(theme.supportingText)
                }

                Spacer(minLength: 4)

                if existing != nil {
                    HStack(spacing: 4) {
                        RelayIndicatorLamp(isLit: true, color: Color(hex: 0x1E874B), size: 7)
                        Text("已打卡")
                            .font(theme.textFont(.caption2, weight: .bold))
                            .foregroundStyle(.green)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(Color.green.opacity(0.12), in: RoundedRectangle(cornerRadius: 3, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .strokeBorder(Color.green.opacity(0.55), lineWidth: 0.9)
                    }
                }
            }

            Text(s.features)
                .font(theme.textFont(.caption))
                .foregroundStyle(theme.supportingText)

            HStack(spacing: 8) {
                if let existing {
                    ThemedSmallPillButton(title: "查看车型详情", icon: "info.circle") {
                        AppHaptics.lightTap()
                        inspectingRecord = existing
                    }

                    ThemedSmallPillButton(title: "取消打卡", icon: "xmark.circle") {
                        store.removeTrainCheckIn(trainNumber: existing.trainNumber)
                        AppHaptics.lightTap()
                        showToast("已取消 \(match.trainNumber) 打卡")
                    }
                } else {
                    ThemedPrimaryButton(
                        title: "打卡这列车（\(match.trainNumber)）",
                        icon: "checkmark.circle.fill",
                        height: 36
                    ) {
                        store.checkInTrain(
                            number: match.trainNumber,
                            modelCode: s.modelCode,
                            lineName: s.lineName
                        )
                        AppHaptics.success()
                        showToast("已打卡 \(s.lineName) \(match.trainNumber)（\(s.modelCode)）")
                    }
                }
            }
        }
        .padding(13)
        .background(s.lineColor.opacity(0.08), in: RoundedRectangle(cornerRadius: theme.innerControlCornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: theme.innerControlCornerRadius, style: .continuous)
                .strokeBorder(s.lineColor.opacity(0.45), lineWidth: 1)
        }
    }

    // MARK: - 3. Sub-Tab Switcher

    private var subTabBar: some View {
        HStack(spacing: 6) {
            ForEach(FleetSubTab.allCases) { tab in
                let active = selectedTab == tab
                Button {
                    guard selectedTab != tab else { return }
                    AppHaptics.selection()
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                        selectedTab = tab
                    }
                } label: {
                    Text(tab == .myRecords ? "\(tab.title)（\(store.trainCheckIns.count)）" : tab.title)
                        .font(theme.textFont(.subheadline, weight: active ? .semibold : .medium))
                        .foregroundStyle(active ? theme.onPrimary : .primary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background {
                            if active {
                                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                    .fill(theme.primary)
                                    .matchedGeometryEffect(id: "fleetSubTabPill", in: fleetTabNS)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .themedCard(theme, cornerRadius: 4)
    }

    // MARK: - 4. Browse By Line & Interactive Train Number Grids

    private var lineSelectorBar: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(fleet.lineNamesOrdered, id: \.self) { lineName in
                        let seriesList = fleet.seriesByLine[lineName] ?? []
                        let color = seriesList.first?.lineColor ?? theme.primary
                        let darkText = seriesList.first?.usesDarkForeground ?? false
                        let isSelected = selectedLineName == lineName
                        let checkedInLine = store.trainCheckIns.filter { $0.lineName == lineName }.count

                        Button {
                            AppHaptics.selection()
                            withAnimation(.snappy(duration: 0.22)) {
                                selectedLineName = lineName
                                if let first = seriesList.first {
                                    expandedSeriesIDs.insert(first.id)
                                }
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Text(shortLabel(for: lineName))
                                    .font(theme.textFont(.caption2, weight: .bold))
                                    .foregroundStyle(darkText ? Color.black : Color.white)
                                    .padding(.horizontal, 6.5)
                                    .padding(.vertical, 2.5)
                                    .background(color, in: RoundedRectangle(cornerRadius: 2.5, style: .continuous))

                                if checkedInLine > 0 {
                                    Text("\(checkedInLine)")
                                        .font(theme.textFont(size: 10, weight: .bold, monospacedDigits: true))
                                        .foregroundStyle(isSelected ? theme.primary : theme.supportingText)
                                }
                            }
                            .padding(.horizontal, 7)
                            .padding(.vertical, 5)
                            .background(
                                isSelected ? theme.card : theme.surfaceContainer,
                                in: RoundedRectangle(cornerRadius: 3, style: .continuous)
                            )
                            .overlay {
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .strokeBorder(
                                        isSelected ? color : theme.panelFrame.opacity(0.6),
                                        lineWidth: isSelected ? 1.8 : 0.9
                                    )
                            }
                        }
                        .buttonStyle(.plain)
                        .id(lineName)
                    }
                }
                .padding(.vertical, 2)
            }
            .onAppear {
                proxy.scrollTo(selectedLineName, anchor: .center)
            }
            .onChange(of: selectedLineName) { _, newLine in
                withAnimation(.snappy(duration: 0.22)) {
                    proxy.scrollTo(newLine, anchor: .center)
                }
            }
        }
    }

    private var lineSeriesList: some View {
        let seriesList = fleet.seriesByLine[selectedLineName] ?? []
        return LazyVStack(spacing: 12) {
            ForEach(seriesList) { series in
                seriesCard(series: series)
            }
        }
    }

    private var searchResultsSection: some View {
        let cleanedQuery = searchText
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
            .replacingOccurrences(of: " ", with: "")
        let res = fleet.search(query: cleanedQuery)
        return VStack(alignment: .leading, spacing: 12) {
            if res.matchingSeries.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("未在内置车型库中找到「\(cleanedQuery)」")
                            .font(theme.textFont(.subheadline, weight: .semibold))
                        Text("若为新交付列车或临时车号，可直接选择线路手动补录并打卡：")
                            .font(theme.textFont(.caption))
                            .foregroundStyle(theme.supportingText)
                    }

                    HStack(spacing: 10) {
                        Text("所属线路")
                            .font(theme.textFont(.caption, weight: .medium))
                            .foregroundStyle(theme.supportingText)

                        Picker("所属线路", selection: $customLineName) {
                            ForEach(fleet.lineNamesOrdered, id: \.self) { line in
                                Text(line).tag(line)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(theme.primary)

                        Spacer(minLength: 4)
                    }

                    TextField("车型代号（选填，例如 18A02、新车型）", text: $customModelCode)
                        .font(theme.textFont(.subheadline))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .themedInnerContainer(theme)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.characters)
                        #endif

                    ThemedPrimaryButton(title: "手动补录并打卡「\(cleanedQuery)」", icon: "plus.circle.fill", height: 38) {
                        let model = customModelCode.trimmingCharacters(in: .whitespacesAndNewlines)
                        let resolvedModel = model.isEmpty ? "自定义车型" : model
                        store.checkInTrain(
                            number: cleanedQuery,
                            modelCode: resolvedModel,
                            lineName: customLineName
                        )
                        AppHaptics.success()
                        showToast("已补录并打卡 \(customLineName) \(cleanedQuery)")
                        customModelCode = ""
                        searchText = ""
                        searchFocused = false
                        selectedTab = .myRecords
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .themedCard(theme)
            } else {
                Text("匹配到 \(res.matchingSeries.count) 个车型系列")
                    .font(theme.textFont(.caption, weight: .semibold))
                    .foregroundStyle(theme.supportingText)
                    .padding(.horizontal, 4)

                ForEach(res.matchingSeries) { series in
                    seriesCard(series: series, forceExpand: res.matchingSeries.count <= 2)
                }
            }
        }
    }

    private func seriesCard(series: MetroTrainSeries, forceExpand: Bool = false) -> some View {
        let checkedNums = Set(store.trainCheckIns.map(\.trainNumber))
        let checkedInSeries = series.trainNumbers.filter { checkedNums.contains($0) }.count
        let isExpanded = forceExpand || expandedSeriesIDs.contains(series.id)

        return VStack(alignment: .leading, spacing: 10) {
            Button {
                AppHaptics.selection()
                withAnimation(.snappy(duration: 0.24)) {
                    if expandedSeriesIDs.contains(series.id) {
                        expandedSeriesIDs.remove(series.id)
                    } else {
                        expandedSeriesIDs.insert(series.id)
                    }
                }
            } label: {
                HStack(alignment: .top, spacing: 12) {
                    TrainHeadPlateView(
                        assetName: series.headAssetName,
                        lineColor: series.lineColor,
                        size: 64
                    )

                    VStack(alignment: .leading, spacing: 5) {
                        HStack(alignment: .center, spacing: 6) {
                            Text(series.modelCode)
                                .font(theme.displayFont(size: 17, weight: .bold))
                                .foregroundStyle(.primary)

                            if let legacy = series.legacyCode {
                                Text("原 \(legacy)")
                                    .font(theme.textFont(.caption2, weight: .medium))
                                    .foregroundStyle(theme.supportingText)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .themedInnerContainer(theme, cornerRadius: 5)
                            }

                            Spacer(minLength: 4)

                            Text("\(checkedInSeries)/\(series.trainNumbers.count)")
                                .font(theme.textFont(.caption, weight: .bold, monospacedDigits: true))
                                .foregroundStyle(checkedInSeries > 0 ? series.lineColor : theme.supportingText)
                                .contentTransition(.numericText())
                                .animation(.spring(response: 0.3, dampingFraction: 0.82), value: checkedInSeries)

                            Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(theme.supportingText)
                        }

                        Text("车号：\(series.rangeLabel) · \(series.formation) · \(series.introYear)年 · \(series.manufacturer)")
                            .font(theme.textFont(.caption2))
                            .foregroundStyle(theme.supportingText)
                            .multilineTextAlignment(.leading)

                        Text(series.features)
                            .font(theme.textFont(.caption2))
                            .foregroundStyle(theme.supportingText.opacity(0.85))
                            .multilineTextAlignment(.leading)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                Divider()
                Text("点击任意列车编号一键打卡（已打卡列车可再次点按查看详情或取消打卡）：")
                    .font(theme.textFont(size: 10.5, weight: .regular))
                    .foregroundStyle(theme.supportingText)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 68), spacing: 6)], spacing: 6) {
                    ForEach(series.trainNumbers, id: \.self) { trainNum in
                        let rec = store.trainCheckIn(for: trainNum)
                        let isLit = rec != nil

                        Button {
                            if let rec {
                                AppHaptics.lightTap()
                                inspectingRecord = rec
                            } else {
                                store.checkInTrain(
                                    number: trainNum,
                                    modelCode: series.modelCode,
                                    lineName: series.lineName
                                )
                                AppHaptics.success()
                                showToast("已打卡 \(series.lineName) \(trainNum)（\(series.modelCode)）")
                            }
                        } label: {
                            Text(trainNum)
                                .font(theme.textFont(.caption2, weight: isLit ? .bold : .medium, monospacedDigits: true))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                                .foregroundStyle(isLit ? (series.usesDarkForeground ? Color.black : Color.white) : .primary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .padding(.horizontal, 4)
                                .background(
                                    isLit ? series.lineColor : theme.surfaceContainer,
                                    in: RoundedRectangle(cornerRadius: 3, style: .continuous)
                                )
                                .overlay {
                                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                                        .strokeBorder(
                                            isLit ? theme.panelFrame.opacity(0.75) : theme.outlineVariant,
                                            lineWidth: isLit ? 1.0 : 0.85
                                        )
                                }
                        }
                        .buttonStyle(ThemedPressStyle())
                    }
                }
            }
        }
        .padding(14)
        .themedCard(theme)
    }

    // MARK: - 5. My Checked-In Train Records (Grouped By Line, Sorted By Train Number)

    private struct LineTrainGroup: Identifiable {
        let lineName: String
        let records: [TrainCheckInRecord]
        var id: String { lineName }
    }

    private var groupedTrainRecords: [LineTrainGroup] {
        let grouped = Dictionary(grouping: store.trainCheckIns, by: \.lineName)
        let sortedLineNames = grouped.keys.sorted { lhs, rhs in
            let li = fleet.lineNamesOrdered.firstIndex(of: lhs) ?? 999
            let ri = fleet.lineNamesOrdered.firstIndex(of: rhs) ?? 999
            if li != ri { return li < ri }
            return lhs < rhs
        }
        return sortedLineNames.map { lineName in
            let sortedRecs = (grouped[lineName] ?? []).sorted {
                $0.trainNumber.localizedStandardCompare($1.trainNumber) == .orderedAscending
            }
            return LineTrainGroup(lineName: lineName, records: sortedRecs)
        }
    }

    private var myTrainRecordsSection: some View {
        LazyVStack(alignment: .leading, spacing: 12) {
            if store.trainCheckIns.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "tram.fill")
                        .font(.title2)
                        .foregroundStyle(theme.supportingText.opacity(0.5))
                    Text("还没有打卡过列车")
                        .font(theme.textFont(.subheadline, weight: .semibold))
                    Text("在上方搜索框输入车厢内看到的车组号（如 1152）或车厢号（如 110521），或在「车号查询与打卡」里点选具体列车即可手动打卡。")
                        .font(theme.textFont(.caption))
                        .foregroundStyle(theme.supportingText)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(24)
                .themedCard(theme)
            } else {
                ForEach(groupedTrainRecords) { group in
                    let lineVis = fleet.lineVisual(for: group.lineName)
                    let lineColor = lineVis?.color ?? theme.primary
                    let darkText = lineVis?.darkText ?? false

                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            Text(group.lineName)
                                .font(theme.textFont(.caption, weight: .bold))
                                .foregroundStyle(darkText ? Color.black : Color.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3.5)
                                .background(lineColor, in: RoundedRectangle(cornerRadius: 6, style: .continuous))

                            Spacer(minLength: 4)

                            Text("已打卡 \(group.records.count) 列")
                                .font(theme.textFont(.caption2, weight: .semibold, monospacedDigits: true))
                                .foregroundStyle(theme.supportingText)
                        }

                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 138), spacing: 8)], spacing: 8) {
                            ForEach(group.records) { rec in
                                let recSeries = fleet.series(for: rec.modelCode)
                                let headAsset = MetroFleetDatabase.trainHeadAssetName(
                                    seriesID: recSeries?.id,
                                    modelCode: rec.modelCode,
                                    trainNumber: rec.trainNumber
                                )
                                Button {
                                    AppHaptics.lightTap()
                                    inspectingRecord = rec
                                } label: {
                                    HStack(spacing: 7) {
                                        TrainHeadPlateView(
                                            assetName: headAsset,
                                            lineColor: lineColor,
                                            size: 28,
                                            showFrame: false
                                        )

                                        Text(rec.trainNumber)
                                            .font(theme.textFont(.subheadline, weight: .bold, monospacedDigits: true))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.8)

                                        Spacer(minLength: 2)

                                        Text(rec.modelCode)
                                            .font(theme.textFont(size: 10, weight: .semibold))
                                            .foregroundStyle(darkText ? Color.black : Color.white)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(lineColor, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                                            .lineLimit(1)
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 7)
                                    .themedInnerContainer(theme, cornerRadius: 3)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(14)
                    .themedCard(theme)
                }
            }
        }
    }

    private func guessLineName(from raw: String) -> String? {
        let q = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard q.count >= 2 else { return nil }
        if q.hasPrefix("JC") { return "机场联络线" }
        if q.hasPrefix("NH") { return "南汇线" }
        if q.hasPrefix("T01") { return "浦江线" }
        if q.hasPrefix("SMT") { return "磁浮线" }
        if q.hasPrefix("CRH") { return "金山铁路" }
        let prefix2 = String(q.prefix(2))
        if let lineNum = Int(prefix2) {
            let candidate = "\(lineNum)号线"
            if fleet.lineNamesOrdered.contains(candidate) {
                return candidate
            }
        }
        return nil
    }

    private func shortLabel(for lineName: String) -> String {
        switch lineName {
        case "机场联络线": "机场线"
        case "金山铁路": "金山"
        case "磁浮线": "磁浮"
        case "南汇线": "南汇"
        case "浦江线": "浦江"
        default: lineName.replacingOccurrences(of: "号线", with: "")
        }
    }

    private func showToast(_ message: String) {
        toastMessage = message
        toastAt = .now
    }
}

// MARK: - Checked-In Train Detail Sheet (No Ride Count, Notes, or Dates)

private struct TrainDetailSheet: View {
    @Environment(CommuteStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appTheme) private var theme

    let record: TrainCheckInRecord
    let onRemove: () -> Void

    @State private var confirmingRemove = false

    private var series: MetroTrainSeries? {
        MetroFleetDatabase.shared.series(for: record.modelCode)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    let lineColor = series?.lineColor
                        ?? MetroFleetDatabase.shared.lineVisual(for: record.lineName)?.color
                        ?? theme.primary
                    let headAsset = MetroFleetDatabase.trainHeadAssetName(
                        seriesID: series?.id,
                        modelCode: record.modelCode,
                        trainNumber: record.trainNumber
                    )
                    HStack(spacing: 14) {
                        TrainHeadPlateView(
                            assetName: headAsset,
                            lineColor: lineColor,
                            size: 104
                        )
                        VStack(alignment: .leading, spacing: 5) {
                            Text(record.trainNumber)
                                .font(theme.displayFont(size: 24, weight: .bold))
                                .foregroundStyle(.primary)
                            Text("\(record.lineName) · \(record.modelCode)")
                                .font(theme.textFont(.subheadline, weight: .semibold))
                                .foregroundStyle(lineColor)
                            if let s = series {
                                Text("\(s.formation) · 最高 \(s.maxSpeedKmh) km/h")
                                    .font(theme.textFont(.caption))
                                    .foregroundStyle(theme.supportingText)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 4)
                }

                Section("车辆信息") {
                    LabeledContent("列车编号", value: record.trainNumber)
                    LabeledContent("所属线路", value: record.lineName)
                    LabeledContent("车型代号", value: record.modelCode)
                    if let s = series {
                        LabeledContent("编组规格", value: s.formation)
                        LabeledContent("制造厂商", value: s.manufacturer)
                        LabeledContent("投运年份", value: "\(s.introYear) 年")
                        LabeledContent("最高速度", value: "\(s.maxSpeedKmh) km/h")
                        VStack(alignment: .leading, spacing: 4) {
                            Text("车型简介")
                                .font(theme.textFont(.caption))
                                .foregroundStyle(theme.supportingText)
                            Text(s.features)
                                .font(theme.textFont(.subheadline))
                        }
                        .padding(.vertical, 2)
                    }
                }

                Section {
                    Button(role: .destructive) {
                        confirmingRemove = true
                    } label: {
                        Label("取消该列车打卡", systemImage: "trash")
                    }
                }
            }
            .scrollContentBackground(theme.isFlatChrome ? .hidden : .automatic)
            .themedPageBackground(theme)
            .navigationTitle("列车详情")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        AppHaptics.lightTap()
                        dismiss()
                    }
                    .font(theme.textFont(.body, weight: .semibold))
                }
            }
            .confirmationDialog(
                "确认取消 \(record.trainNumber) 的打卡记录？",
                isPresented: $confirmingRemove,
                titleVisibility: .visible
            ) {
                Button("确认取消打卡", role: .destructive) {
                    store.removeTrainCheckIn(trainNumber: record.trainNumber)
                    AppHaptics.lightTap()
                    onRemove()
                    dismiss()
                }
                Button("返回", role: .cancel) {}
            }
        }
    }
}
