import SwiftUI

struct MetroMapCheckInView: View {
    @Environment(CommuteStore.self) private var store
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    var isEmbeddedInTab: Bool = true
    var openBackup: (() -> Void)? = nil
    var openSettings: (() -> Void)? = nil

    @State private var displayMode: MapDisplayMode = .lineDiagram
    @State private var selectedLineID: Int = 1 // Default to Line 2
    @State private var rangeAnchorStationID: Int? = nil
    @State private var highlightedStationID: Int? = nil
    @State private var stationQuery: String = ""
    @State private var showingVisitedStations = false
    @State private var confirmingClear = false
    @State private var toastMessage = ""
    @State private var toastAt: Date? = nil
    @FocusState private var searchFocused: Bool
    @Namespace private var mapModeNS

    private enum MapDisplayMode: String, CaseIterable, Identifiable {
        case lineDiagram
        case networkOverview

        var id: Self { self }

        var title: String {
            switch self {
            case .lineDiagram: "线路打卡"
            case .networkOverview: "全网总览"
            }
        }
    }

    private var fullMap: MetroFullMapNetwork { store.fullMap }
    private var checkedSet: Set<String> { store.checkedInSegments }

    private var selectedLine: FullMapLineInfo? {
        fullMap.line(for: selectedLineID) ?? fullMap.lines.first
    }

    private var stationSearchResults: [FullMapStation] {
        let q = stationQuery
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: " ", with: "")
        guard !q.isEmpty else { return [] }
        return fullMap.stations
            .filter { st in
                st.name.lowercased().contains(q)
                    || st.initials.contains(q)
                    || st.fullPinyin.contains(q)
            }
            .sorted { a, b in
                let aExact = a.name.lowercased().hasPrefix(q) || a.initials == q
                let bExact = b.name.lowercased().hasPrefix(q) || b.initials == q
                if aExact != bExact { return aExact }
                if a.lineIDs.count != b.lineIDs.count { return a.lineIDs.count > b.lineIDs.count }
                return a.id < b.id
            }
            .prefix(8)
            .map { $0 }
    }

    var body: some View {
        VStack(spacing: 0) {
            if theme.isFlatChrome {
                FlatTopHeaderBar(
                    title: "全路网线路打卡",
                    showBack: !isEmbeddedInTab,
                    onBack: isEmbeddedInTab ? nil : { dismiss() }
                ) {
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
                    footprintSummaryCard

                    quickStationSearchBar

                    modePickerBar

                    if displayMode == .lineDiagram {
                        lineSelectorStrip
                        if let line = selectedLine {
                            lineSchematicCard(line: line)
                        }
                    } else {
                        networkOverviewList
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
        .navigationTitle("全路网线路打卡")
        #if os(iOS)
        .navigationBarTitleDisplayMode(isEmbeddedInTab ? .large : .inline)
        .toolbar(theme.isFlatChrome ? .hidden : .visible, for: .navigationBar)
        #endif
        .toolbar {
            if theme.isApple && isEmbeddedInTab {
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
        .sheet(isPresented: $showingVisitedStations) {
            ThemedScopeView { _ in
                VisitedStationsListSheet { station, lineID in
                    showingVisitedStations = false
                    withAnimation(.snappy(duration: 0.24)) {
                        selectedLineID = lineID
                        displayMode = .lineDiagram
                        highlightedStationID = station.id
                    }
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
            try? await Task.sleep(for: .seconds(2.0))
            if !Task.isCancelled && self.toastAt == toastAt {
                self.toastAt = nil
            }
        }
        .confirmationDialog(
            "清空全部全路网线路打卡记录？",
            isPresented: $confirmingClear,
            titleVisibility: .visible
        ) {
            Button("确认清空", role: .destructive) {
                store.clearCheckIns(scope: .allTime)
                rangeAnchorStationID = nil
                highlightedStationID = nil
                AppHaptics.lightTap()
                showToast("已清空全部全路网打卡")
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将清空全路网已点亮路段（不影响次卡乘车记录与留存卡，随时可点「同步次卡」重新导入）。")
        }
        .onAppear {
            if fullMap.line(for: selectedLineID) == nil, let first = fullMap.lines.first {
                selectedLineID = first.id
            }
        }
    }

    // MARK: - 1. Footprint Summary Hero Card (24 Lines, Strictly Independent of Pass)

    private var footprintSummaryCard: some View {
        let summary = store.footprintSummary(for: .allTime)
        let pct = summary.segmentProgress * 100.0

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("全路网轨交足迹")
                        .font(theme.displayFont(size: 19, weight: .bold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Text("次卡乘车记录自动同步 · 本页可手动补登")
                        .font(theme.textFont(.caption))
                        .foregroundStyle(theme.supportingText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                Spacer(minLength: 6)
                HStack(spacing: 6) {
                    if !store.rideLogs.isEmpty || !store.archivedPasses.isEmpty {
                        Button("同步次卡") {
                            let added = store.syncAllPassRidesToFullMap()
                            AppHaptics.success()
                            showToast(added > 0 ? "已从次卡记录同步新增 \(added) 个路段" : "全部次卡乘车记录均已同步")
                        }
                        .font(theme.textFont(.caption, weight: .semibold))
                        .foregroundStyle(theme.primary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .themedInnerContainer(theme, cornerRadius: theme.pillCornerRadius)
                        .buttonStyle(.plain)
                    }
                    if summary.checkedSegmentCount > 0 {
                        Button("清空") {
                            AppHaptics.lightTap()
                            confirmingClear = true
                        }
                        .font(theme.textFont(.caption, weight: .semibold))
                        .foregroundStyle(.red)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .themedInnerContainer(theme, cornerRadius: theme.pillCornerRadius)
                        .buttonStyle(.plain)
                    }
                }
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ThemedMetricTile(
                    title: "已点亮路段",
                    value: "\(summary.checkedSegmentCount) / \(summary.totalSegmentCount)",
                    subtitle: String(format: "覆盖全网 %.1f%%", pct),
                    tint: theme.primary
                )

                ThemedMetricTile(
                    title: "已打卡里程",
                    value: String(format: "%.1f km", summary.checkedDistanceKm),
                    subtitle: String(format: "全网总长 %.0f km", summary.totalDistanceKm),
                    tint: .teal
                )

                Button {
                    AppHaptics.lightTap()
                    showingVisitedStations = true
                } label: {
                    ThemedMetricTile(
                        title: "已到达站点",
                        value: "\(summary.visitedStationIDs.count) / \(fullMap.stations.count) 站",
                        subtitle: summary.visitedStationIDs.isEmpty ? "点按下方路段点亮" : "点击查看已到站点清单 ›",
                        tint: .orange
                    )
                }
                .buttonStyle(.plain)

                ThemedMetricTile(
                    title: "已乘坐线路",
                    value: "\(summary.riddenLineIDs.count) / \(fullMap.lines.count) 条",
                    subtitle: summary.completedLineIDs.isEmpty
                        ? "19 条地铁 + 5 条市域/磁浮"
                        : "探索度 100% 共 \(summary.completedLineIDs.count) 条",
                    tint: .green
                )
            }

            VStack(alignment: .leading, spacing: 7) {
                RelayTrackProgressBar(
                    progress: summary.segmentProgress,
                    fillColor: summary.segmentProgress >= 0.999 ? Color(hex: 0x229954) : theme.lampColor,
                    slots: 10
                )
                .animation(.snappy(duration: 0.28), value: summary.segmentProgress)

                HStack(spacing: 6) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.caption2)
                        .foregroundStyle(theme.supportingText)
                    Text("次卡乘车记录会自动同步至此，本页用于补登其他乘车路段，全部本机存储")
                        .font(theme.textFont(.caption2))
                        .foregroundStyle(theme.supportingText)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .themedInnerContainer(theme)
        }
        .padding(16)
        .themedCard(theme)
    }

    // MARK: - 2. Quick Station Search & Jump Bar

    private var quickStationSearchBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.subheadline)
                    .foregroundStyle(theme.supportingText)

                TextField("搜站直达线路（如 人民广场、金山卫、rmgc）", text: $stationQuery)
                    .font(theme.textFont(.subheadline))
                    .focused($searchFocused)
                    .autocorrectionDisabled()

                if !stationQuery.isEmpty {
                    Button {
                        stationQuery = ""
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
            .themedCard(theme, cornerRadius: theme.innerControlCornerRadius)

            if !stationSearchResults.isEmpty {
                VStack(spacing: 0) {
                    ForEach(stationSearchResults) { st in
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(st.name)
                                    .font(theme.textFont(.subheadline, weight: .semibold))
                                    .foregroundStyle(.primary)
                                Text(st.initials.uppercased())
                                    .font(theme.textFont(size: 10, weight: .regular))
                                    .foregroundStyle(theme.supportingText)
                            }
                            Spacer(minLength: 6)
                            HStack(spacing: 4) {
                                ForEach(st.lineIDs, id: \.self) { lid in
                                    if let line = fullMap.line(for: lid) {
                                        Button {
                                            AppHaptics.selection()
                                            searchFocused = false
                                            stationQuery = ""
                                            withAnimation(.snappy(duration: 0.24)) {
                                                selectedLineID = lid
                                                displayMode = .lineDiagram
                                                rangeAnchorStationID = nil
                                                highlightedStationID = st.id
                                            }
                                            showToast("已定位至 \(line.name) · \(st.name)")
                                        } label: {
                                            Text(line.shortName)
                                                .font(theme.textFont(.caption2, weight: .bold))
                                                .foregroundStyle(line.usesDarkForeground ? Color.black : Color.white)
                                                .padding(.horizontal, 7)
                                                .padding(.vertical, 3)
                                                .background(line.color, in: RoundedRectangle(cornerRadius: 2.5, style: .continuous))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)

                        if st.id != stationSearchResults.last?.id {
                            Divider().padding(.leading, 12)
                        }
                    }
                }
                .themedCard(theme, cornerRadius: theme.innerControlCornerRadius)
            }
        }
    }

    // MARK: - 3. View Mode Switcher

    private var modePickerBar: some View {
        HStack(spacing: 6) {
            ForEach(MapDisplayMode.allCases) { mode in
                let active = displayMode == mode
                Button {
                    guard displayMode != mode else { return }
                    AppHaptics.selection()
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                        displayMode = mode
                        rangeAnchorStationID = nil
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: mode == .lineDiagram ? "point.topleft.down.to.point.bottomright.curvepath" : "square.grid.2x2")
                            .font(.caption.weight(.semibold))
                        Text(mode.title)
                            .font(theme.textFont(.subheadline, weight: active ? .semibold : .medium))
                    }
                    .foregroundStyle(active ? theme.onPrimary : .primary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background {
                        if active {
                            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                .fill(theme.primary)
                                .matchedGeometryEffect(id: "mapModePill", in: mapModeNS)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .themedCard(theme, cornerRadius: 4)
    }

    // MARK: - 4. 24-Line Horizontal Selector Strip

    private var lineSelectorStrip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(fullMap.lines) { line in
                        let pct = fullMap.explorationPercentage(for: line.id, checked: checkedSet)
                        let isSelected = selectedLine?.id == line.id

                        Button {
                            AppHaptics.selection()
                            withAnimation(.snappy(duration: 0.22)) {
                                selectedLineID = line.id
                                rangeAnchorStationID = nil
                                highlightedStationID = nil
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Text(line.shortName)
                                    .font(theme.textFont(.caption, weight: .bold))
                                    .foregroundStyle(line.usesDarkForeground ? Color.black : Color.white)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2.5)
                                    .background(line.color, in: RoundedRectangle(cornerRadius: 2.5, style: .continuous))

                                if pct == 100 {
                                    Text("100%")
                                        .font(theme.textFont(.caption2, weight: .bold, monospacedDigits: true))
                                        .foregroundStyle(.green)
                                } else if pct > 0 {
                                    Text("\(pct)%")
                                        .font(theme.textFont(.caption2, weight: .semibold, monospacedDigits: true))
                                        .foregroundStyle(isSelected ? line.color : theme.supportingText)
                                }
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 7)
                            .background(
                                isSelected ? theme.card : theme.surfaceContainer,
                                in: RoundedRectangle(cornerRadius: 3, style: .continuous)
                            )
                            .overlay {
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .strokeBorder(
                                        isSelected ? line.color : theme.panelFrame.opacity(0.6),
                                        lineWidth: isSelected ? 1.8 : 0.9
                                    )
                            }
                        }
                        .buttonStyle(.plain)
                        .id(line.id)
                    }
                }
                .padding(.vertical, 2)
            }
            .onAppear {
                proxy.scrollTo(selectedLineID, anchor: .center)
            }
            .onChange(of: selectedLineID) { _, newID in
                withAnimation(.snappy(duration: 0.24)) {
                    proxy.scrollTo(newID, anchor: .center)
                }
            }
        }
    }

    // MARK: - 5. Clean Interactive Single-Line Schematic Diagram

    private func lineSchematicCard(line: FullMapLineInfo) -> some View {
        let allLineSegs = fullMap.segments(for: line.id)
        let checkedSegs = allLineSegs.filter { checkedSet.contains($0.key) }
        let checkedKm = checkedSegs.reduce(0.0) { $0 + $1.distanceKm }
        let totalKm = allLineSegs.reduce(0.0) { $0 + $1.distanceKm }
        let explorationPct = fullMap.explorationPercentage(for: line.id, checked: checkedSet)
        let isAllChecked = explorationPct == 100
        let sections = fullMap.sections(for: line.id)

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 10) {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(line.color)
                    .frame(width: 6, height: 36)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(line.name)
                            .font(theme.displayFont(size: 18, weight: .bold))
                            .lineLimit(1)

                        Text("探索度 \(explorationPct)%")
                            .font(theme.textFont(.caption2, weight: .bold, monospacedDigits: true))
                            .contentTransition(.numericText())
                            .animation(.spring(response: 0.32, dampingFraction: 0.84), value: explorationPct)
                            .foregroundStyle(
                                isAllChecked
                                    ? Color.green
                                    : (explorationPct > 0 ? line.color : theme.supportingText)
                            )
                            .padding(.horizontal, 7.5)
                            .padding(.vertical, 2.5)
                            .background(
                                isAllChecked
                                    ? Color.green.opacity(0.14)
                                    : (explorationPct > 0 ? line.color.opacity(0.13) : theme.surfaceContainer),
                                in: RoundedRectangle(cornerRadius: 3, style: .continuous)
                            )
                            .overlay {
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .strokeBorder(
                                        isAllChecked
                                            ? Color.green.opacity(0.6)
                                            : (explorationPct > 0 ? line.color.opacity(0.55) : theme.outlineVariant),
                                        lineWidth: 0.9
                                    )
                            }
                    }

                    let kindPrefix = line.kind.badgeText.map { "\($0) · " } ?? ""
                    Text("\(kindPrefix)已打卡 \(checkedSegs.count)/\(allLineSegs.count) 段 · \(String(format: "%.1f", checkedKm))/\(String(format: "%.1f", totalKm)) km")
                        .font(theme.textFont(.caption, monospacedDigits: true))
                        .foregroundStyle(theme.supportingText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }

                Spacer(minLength: 6)

                ThemedSmallPillButton(
                    title: isAllChecked ? "清空本线" : "全选本线",
                    icon: isAllChecked ? "xmark" : "checkmark"
                ) {
                    AppHaptics.primaryAction()
                    rangeAnchorStationID = nil
                    store.setEntireLineCheckIn(lineID: line.id, checked: !isAllChecked)
                    showToast(isAllChecked ? "已清空 \(line.name)" : "\(line.name) 探索度已达 100%")
                }
            }

            // Range Selection Hint / Anchor Banner
            HStack(spacing: 8) {
                Image(systemName: rangeAnchorStationID == nil ? "hand.tap" : "scope")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(rangeAnchorStationID == nil ? theme.supportingText : line.color)

                if let anchorID = rangeAnchorStationID,
                   let anchorName = fullMap.station(for: anchorID)?.name {
                    Text("已选起点「\(anchorName)」— 点击本线另一站批量点亮/取消区间")
                        .font(theme.textFont(.caption, weight: .medium))
                        .foregroundStyle(.primary)
                    Spacer(minLength: 4)
                    Button("取消") {
                        AppHaptics.lightTap()
                        rangeAnchorStationID = nil
                    }
                    .font(theme.textFont(.caption, weight: .semibold))
                    .foregroundStyle(theme.primary)
                } else {
                    Text("点按「路段条」逐段打卡；依次点按两个「站点」一键勾选整段区间；点换乘标牌直达对应线路")
                        .font(theme.textFont(.caption2))
                        .foregroundStyle(theme.supportingText)
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .background(
                rangeAnchorStationID == nil ? theme.surfaceContainer : line.color.opacity(0.12),
                in: RoundedRectangle(cornerRadius: theme.innerControlCornerRadius, style: .continuous)
            )
            .overlay {
                if rangeAnchorStationID != nil {
                    RoundedRectangle(cornerRadius: theme.innerControlCornerRadius, style: .continuous)
                        .strokeBorder(line.color.opacity(0.6), lineWidth: 1)
                }
            }

            ForEach(sections) { section in
                VStack(alignment: .leading, spacing: 0) {
                    if sections.count > 1 || section.isLoop {
                        HStack(spacing: 6) {
                            Image(systemName: section.isLoop ? "arrow.triangle.2.circlepath" : (section.isBranch ? "arrow.triangle.branch" : "arrow.left.and.right"))
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(line.color)
                            Text(section.title)
                                .font(theme.textFont(.caption, weight: .semibold))
                                .foregroundStyle(theme.supportingText)
                        }
                        .padding(.top, section.isBranch ? 14 : 2)
                        .padding(.bottom, 8)
                    }

                    schematicSectionRows(line: line, section: section)
                }
            }
        }
        .padding(16)
        .themedCard(theme)
    }

    @ViewBuilder
    private func schematicSectionRows(line: FullMapLineInfo, section: MetroLineTrackSection) -> some View {
        let count = section.stationIDs.count
        VStack(spacing: 0) {
            ForEach(0..<count, id: \.self) { idx in
                let stID = section.stationIDs[idx]
                let prevSeg: MetroTrackSegment? = if idx > 0 {
                    section.segments[idx - 1]
                } else if section.isLoop, let closing = section.segments.last {
                    closing
                } else {
                    nil
                }
                let nextSeg: MetroTrackSegment? = if idx < section.segments.count {
                    section.segments[idx]
                } else {
                    nil
                }

                if let station = fullMap.station(for: stID) {
                    stationRow(
                        line: line,
                        station: station,
                        hasTopTrack: prevSeg != nil,
                        topChecked: prevSeg.map { checkedSet.contains($0.key) } ?? false,
                        hasBottomTrack: nextSeg != nil,
                        bottomChecked: nextSeg.map { checkedSet.contains($0.key) } ?? false
                    )
                }

                if let seg = nextSeg {
                    let isClosingLoop = section.isLoop && idx == count - 1
                    let toName = isClosingLoop
                        ? (fullMap.station(for: section.stationIDs.first ?? seg.toID)?.name ?? "")
                        : nil
                    segmentRow(
                        line: line,
                        segment: seg,
                        closingLoopTargetName: toName
                    )
                }
            }
        }
    }

    private func stationRow(
        line: FullMapLineInfo,
        station: FullMapStation,
        hasTopTrack: Bool,
        topChecked: Bool,
        hasBottomTrack: Bool,
        bottomChecked: Bool
    ) -> some View {
        let isAnchor = rangeAnchorStationID == station.id
        let isHighlighted = highlightedStationID == station.id
        let isVisited = topChecked || bottomChecked
        let otherLineIDs = station.lineIDs.filter { $0 != line.id }
        let inactiveTrack = theme.supportingText.opacity(0.24)

        return HStack(spacing: 10) {
            ZStack {
                VStack(spacing: 0) {
                    Rectangle()
                        .fill(hasTopTrack ? (topChecked ? line.color : inactiveTrack) : .clear)
                        .frame(width: topChecked ? 5 : 3)
                    Rectangle()
                        .fill(hasBottomTrack ? (bottomChecked ? line.color : inactiveTrack) : .clear)
                        .frame(width: bottomChecked ? 5 : 3)
                }

                if isAnchor || isHighlighted {
                    Circle()
                        .fill(line.color.opacity(0.22))
                        .frame(width: 24, height: 24)
                }

                if station.isTransfer {
                    Circle()
                        .fill(theme.card)
                        .frame(width: 15, height: 15)
                        .overlay {
                            Circle()
                                .strokeBorder(isVisited || isAnchor || isHighlighted ? line.color : theme.supportingText.opacity(0.55), lineWidth: 3)
                        }
                } else {
                    Circle()
                        .fill(isVisited || isAnchor || isHighlighted ? line.color : theme.card)
                        .frame(width: 11, height: 11)
                        .overlay {
                            Circle()
                                .strokeBorder(isVisited || isAnchor || isHighlighted ? line.color : theme.supportingText.opacity(0.5), lineWidth: 2)
                        }
                }
            }
            .frame(width: 28, height: 34)

            Button {
                highlightedStationID = nil
                handleStationTap(lineID: line.id, station: station)
            } label: {
                HStack(spacing: 6) {
                    Text(station.name)
                        .font(theme.textFont(.subheadline, weight: (isVisited || isAnchor || isHighlighted) ? .semibold : .regular))
                        .foregroundStyle((isVisited || isAnchor || isHighlighted) ? .primary : theme.supportingText)
                        .lineLimit(1)

                    if isAnchor {
                        Text("起点")
                            .font(theme.textFont(.caption2, weight: .bold))
                            .foregroundStyle(line.usesDarkForeground ? Color.black : Color.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(line.color, in: Capsule())
                    } else if isHighlighted {
                        Text("已定位")
                            .font(theme.textFont(.caption2, weight: .semibold))
                            .foregroundStyle(theme.onPrimaryContainer)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(theme.primaryContainer, in: Capsule())
                    }

                    Spacer(minLength: 4)
                }
                .frame(minHeight: 34)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if !otherLineIDs.isEmpty {
                HStack(spacing: 3) {
                    ForEach(otherLineIDs.prefix(4), id: \.self) { lid in
                        if let transferLine = fullMap.line(for: lid) {
                            Button {
                                AppHaptics.selection()
                                withAnimation(.snappy(duration: 0.22)) {
                                    selectedLineID = lid
                                    rangeAnchorStationID = nil
                                    highlightedStationID = station.id
                                }
                                showToast("已切换至 \(transferLine.name)")
                            } label: {
                                Text(transferLine.shortName)
                                    .font(theme.textFont(.caption2, weight: .bold))
                                    .foregroundStyle(transferLine.usesDarkForeground ? Color.black : Color.white)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2.5)
                                    .background(transferLine.color, in: RoundedRectangle(cornerRadius: 2.5, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private func segmentRow(
        line: FullMapLineInfo,
        segment: MetroTrackSegment,
        closingLoopTargetName: String?
    ) -> some View {
        let checked = checkedSet.contains(segment.key)
        let inactiveTrack = theme.supportingText.opacity(0.24)

        return Button {
            AppHaptics.selection()
            withAnimation(.snappy(duration: 0.18)) {
                store.toggleSegmentCheckIn(segment.key, scope: .allTime, syncWithCurrentPass: false)
            }
        } label: {
            HStack(spacing: 10) {
                Rectangle()
                    .fill(checked ? line.color : inactiveTrack)
                    .frame(width: checked ? 5 : 3)
                    .frame(width: 28, height: 30)

                HStack(spacing: 6) {
                    Image(systemName: checked ? "checkmark.circle.fill" : "circle.dashed")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(checked ? line.color : theme.supportingText.opacity(0.65))

                    if let target = closingLoopTargetName {
                        Text("环线闭合 ↻ \(target)")
                            .font(theme.textFont(.caption2, weight: checked ? .semibold : .regular))
                            .foregroundStyle(checked ? .primary : theme.supportingText)
                    } else {
                        Text(checked ? "已乘坐该区间" : "点按标记路段")
                            .font(theme.textFont(.caption2, weight: checked ? .semibold : .regular))
                            .foregroundStyle(checked ? .primary : theme.supportingText.opacity(0.8))
                    }

                    Spacer(minLength: 4)

                    Text(String(format: "%.1f km", segment.distanceKm))
                        .font(theme.textFont(.caption2, monospacedDigits: true))
                        .foregroundStyle(theme.supportingText)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    checked ? line.color.opacity(0.13) : theme.surfaceContainer.opacity(0.85),
                    in: RoundedRectangle(cornerRadius: 3, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .strokeBorder(checked ? line.color.opacity(0.6) : theme.outlineVariant.opacity(0.7), lineWidth: 0.9)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(ThemedPressStyle())
    }

    private func handleStationTap(lineID: Int, station: FullMapStation) {
        if let anchor = rangeAnchorStationID {
            if anchor == station.id {
                AppHaptics.lightTap()
                rangeAnchorStationID = nil
                return
            }
            let result = store.toggleLineRangeCheckIn(
                lineID: lineID,
                from: anchor,
                to: station.id,
                scope: .allTime,
                syncWithCurrentPass: false
            )
            rangeAnchorStationID = nil
            if result.count > 0 {
                AppHaptics.success()
                showToast(result.marked
                          ? "已点亮区间共 \(result.count) 个路段"
                          : "已取消区间共 \(result.count) 个路段")
            }
        } else {
            AppHaptics.selection()
            rangeAnchorStationID = station.id
        }
    }

    // MARK: - 6. Full Network 24-Line Overview Matrix (Grouped: Metro vs Suburban/Maglev)

    private var networkOverviewList: some View {
        let metroLines = fullMap.lines.filter { $0.kind.isPassEligible }
        let extendedLines = fullMap.lines.filter { !$0.kind.isPassEligible }

        return VStack(alignment: .leading, spacing: 18) {
            overviewGroup(title: "常规轨道交通（\(metroLines.count) 条 · 适用次卡）", lines: metroLines)
            overviewGroup(title: "市域铁路、磁浮与崇明线（\(extendedLines.count) 条 · 非次卡线）", lines: extendedLines)
        }
    }

    private func overviewGroup(title: String, lines: [FullMapLineInfo]) -> some View {
        LazyVStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(theme.textFont(.footnote, weight: .semibold))
                .foregroundStyle(theme.supportingText)
                .padding(.horizontal, 4)

            ForEach(lines) { line in
                let lineSegs = orderedSegments(for: line.id)
                let checkedCount = lineSegs.filter { checkedSet.contains($0.key) }.count
                let checkedKm = lineSegs.filter { checkedSet.contains($0.key) }.reduce(0.0) { $0 + $1.distanceKm }
                let totalKm = lineSegs.reduce(0.0) { $0 + $1.distanceKm }
                let explorationPct = fullMap.explorationPercentage(for: line.id, checked: checkedSet)
                let isComplete = explorationPct == 100

                Button {
                    AppHaptics.selection()
                    withAnimation(.snappy(duration: 0.24)) {
                        selectedLineID = line.id
                        displayMode = .lineDiagram
                        rangeAnchorStationID = nil
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 9) {
                        HStack(spacing: 7) {
                            Text(line.name)
                                .font(theme.textFont(.caption, weight: .bold))
                                .foregroundStyle(line.usesDarkForeground ? Color.black : Color.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(line.color, in: RoundedRectangle(cornerRadius: 2.5, style: .continuous))

                            Text("探索度 \(explorationPct)%")
                                .font(theme.textFont(.caption2, weight: .bold, monospacedDigits: true))
                                .foregroundStyle(
                                    isComplete
                                        ? Color.green
                                        : (explorationPct > 0 ? line.color : theme.supportingText)
                                )
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2.5)
                                .background(
                                    isComplete
                                        ? Color.green.opacity(0.14)
                                        : (explorationPct > 0 ? line.color.opacity(0.12) : theme.surfaceContainer),
                                    in: RoundedRectangle(cornerRadius: 3, style: .continuous)
                                )
                                .overlay {
                                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                                        .strokeBorder(
                                            isComplete
                                                ? Color.green.opacity(0.6)
                                                : (explorationPct > 0 ? line.color.opacity(0.55) : theme.outlineVariant),
                                            lineWidth: 0.9
                                        )
                                }

                            Spacer(minLength: 4)

                            Text("\(checkedCount)/\(lineSegs.count) 段")
                                .font(theme.textFont(.caption, weight: .semibold, monospacedDigits: true))
                                .foregroundStyle(checkedCount > 0 ? .primary : theme.supportingText)

                            Text("· \(String(format: "%.1f", checkedKm))/\(String(format: "%.0f", totalKm)) km")
                                .font(theme.textFont(.caption2, monospacedDigits: true))
                                .foregroundStyle(theme.supportingText)

                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(theme.supportingText.opacity(0.65))
                        }

                        HStack(spacing: 1.5) {
                            ForEach(lineSegs) { seg in
                                let lit = checkedSet.contains(seg.key)
                                RoundedRectangle(cornerRadius: 2, style: .continuous)
                                    .fill(lit ? line.color : theme.supportingText.opacity(0.18))
                                    .frame(height: 8)
                            }
                        }
                    }
                    .padding(13)
                    .themedCard(theme)
                    .contentShape(Rectangle())
                }
                .buttonStyle(ThemedPressStyle())
            }
        }
    }

    private func orderedSegments(for lineID: Int) -> [MetroTrackSegment] {
        let sections = fullMap.sections(for: lineID)
        let flat = sections.flatMap(\.segments)
        return flat.isEmpty ? fullMap.segments(for: lineID) : flat
    }

    private func showToast(_ message: String) {
        toastMessage = message
        toastAt = .now
    }
}

// MARK: - Visited Stations Directory Sheet

private struct VisitedStationsListSheet: View {
    @Environment(CommuteStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appTheme) private var theme

    let onJump: (FullMapStation, Int) -> Void

    @State private var query: String = ""

    private var visitedStations: [FullMapStation] {
        let ids = store.footprintSummary(for: .allTime).visitedStationIDs
        let all = ids.sorted().compactMap { store.fullMap.station(for: $0) }
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return all }
        return all.filter {
            $0.name.lowercased().contains(q)
                || $0.initials.contains(q)
                || $0.fullPinyin.contains(q)
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if visitedStations.isEmpty {
                    ContentUnavailableView(
                        query.isEmpty ? "还没有已打卡到达的站点" : "未找到匹配站点",
                        systemImage: "mappin.slash",
                        description: Text(query.isEmpty ? "在「线路打卡」中点亮任意路段后，沿线站点会自动汇总于此。" : "换个关键词试试。")
                    )
                } else {
                    List {
                        Section("已到达 \(visitedStations.count) 座车站（点线路标牌跳转）") {
                            ForEach(visitedStations) { st in
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(st.name)
                                            .font(theme.textFont(.subheadline, weight: .semibold))
                                        Text("\(st.initials.uppercased()) · \(st.fullPinyin)")
                                            .font(theme.textFont(.caption2))
                                            .foregroundStyle(theme.supportingText)
                                    }
                                    Spacer(minLength: 6)
                                    HStack(spacing: 4) {
                                        ForEach(st.lineIDs, id: \.self) { lid in
                                            if let line = store.fullMap.line(for: lid) {
                                                Button {
                                                    AppHaptics.selection()
                                                    onJump(st, lid)
                                                } label: {
                                                    Text(line.shortName)
                                                        .font(theme.textFont(.caption2, weight: .bold))
                                                        .foregroundStyle(line.usesDarkForeground ? Color.black : Color.white)
                                                        .padding(.horizontal, 6.5)
                                                        .padding(.vertical, 2.5)
                                                        .background(line.color, in: RoundedRectangle(cornerRadius: 2.5, style: .continuous))
                                                }
                                                .buttonStyle(.plain)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    #if os(iOS)
                    .listStyle(.insetGrouped)
                    #endif
                    .scrollContentBackground(theme.isFlatChrome ? .hidden : .automatic)
                    .themedPageBackground(theme)
                }
            }
            .navigationTitle("已打卡到达站点")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .searchable(text: $query, prompt: "搜索已打卡站名或拼音")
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
}
