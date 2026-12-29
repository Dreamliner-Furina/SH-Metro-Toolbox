import SwiftUI

// MARK: - Wrapping Tag Flow Layout (iOS 16+ Native Layout)

struct MetroTagFlowLayout: Layout {
    var horizontalSpacing: CGFloat = 6
    var verticalSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var usedWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                x = 0
                y += rowHeight + verticalSpacing
                rowHeight = 0
            }
            x += size.width
            usedWidth = max(usedWidth, x)
            x += horizontalSpacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: usedWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + verticalSpacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + horizontalSpacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

// MARK: - Collectible Retained Pass Card

struct ArchivedPassCardView: View {
    @Environment(CommuteStore.self) private var store
    @Environment(\.appTheme) private var theme

    let pass: ArchivedMetroPass
    var compactPreviewLimit: Int = 8
    var onTap: (() -> Void)? = nil

    private var riddenLines: [FullMapLineInfo] {
        pass.riddenLineNames.compactMap { name in
            store.fullMap.lineID(named: name).flatMap { store.fullMap.line(for: $0) }
        }
    }

    private var checkedKm: Double {
        pass.checkedDistanceKm(in: store.network)
    }

    var body: some View {
        let content = VStack(alignment: .leading, spacing: 0) {
            // Top multi-line color ribbon representing ridden metro lines
            lineColorRibbon
                .frame(height: 5)

            VStack(alignment: .leading, spacing: 12) {
                // Header: Pass Title, Period & Outcome Stamp
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            HStack(spacing: 4) {
                                Image(systemName: "ticket.fill")
                                    .font(.caption2.weight(.bold))
                                Text("\(pass.totalRides)次卡 · 留存")
                                    .font(theme.textFont(.caption2, weight: .semibold))
                            }
                            .foregroundStyle(theme.onPrimaryContainer)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(
                                theme.primaryContainer,
                                in: RoundedRectangle(cornerRadius: theme.pillCornerRadius, style: .continuous)
                            )

                            Text(pass.periodText)
                                .font(theme.textFont(.caption2, monospacedDigits: true))
                                .foregroundStyle(theme.supportingText)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }

                        Text(pass.title)
                            .font(theme.displayFont(size: 17, weight: .bold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 6)

                    outcomeStamp
                }

                // Core Numeric Strip
                HStack(spacing: 8) {
                    compactMetric(
                        label: "乘车次数",
                        value: "\(pass.usedRides)/\(pass.totalRides) 次"
                    )
                    compactMetric(
                        label: "次卡花费",
                        value: "¥\(CommuteStore.formatYuan(pass.passTotalWithBus))"
                    )
                    compactMetric(
                        label: checkedKm > 0.05 ? "打卡里程" : "正常刷卡价",
                        value: checkedKm > 0.05
                            ? String(format: "%.1f km", checkedKm)
                            : "¥\(String(format: "%.1f", pass.passBusCashCost > 0.001 ? pass.normalTotalWithBus : pass.normalMetroTotal))"
                    )
                }

                // Ridden Metro Lines Section
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 5) {
                        Image(systemName: "tram.fill")
                            .font(.caption2)
                            .foregroundStyle(theme.primary)
                        Text("乘坐线路（\(riddenLines.count) 条）")
                            .font(theme.textFont(.caption2, weight: .semibold))
                            .foregroundStyle(theme.supportingText)
                    }

                    if riddenLines.isEmpty {
                        Text("未标记具体线路（可在乘车记录中编辑实际乘坐线路）")
                            .font(theme.textFont(.caption2))
                            .foregroundStyle(theme.supportingText.opacity(0.8))
                    } else {
                        MetroTagFlowLayout(horizontalSpacing: 5, verticalSpacing: 5) {
                            ForEach(riddenLines) { line in
                                Text(line.name)
                                    .font(theme.textFont(.caption2, weight: .bold))
                                    .foregroundStyle(line.usesDarkForeground ? Color.black : Color.white)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 2.5)
                                    .background(line.color, in: RoundedRectangle(cornerRadius: 2.5, style: .continuous))
                            }
                        }
                    }
                }

                // Visited Stations Section
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 5) {
                        Image(systemName: "mappin.and.ellipse")
                            .font(.caption2)
                            .foregroundStyle(theme.primary)
                        Text("到达站点（\(pass.visitedStationNames.count) 站）")
                            .font(theme.textFont(.caption2, weight: .semibold))
                            .foregroundStyle(theme.supportingText)
                        Spacer()
                        if onTap != nil {
                            HStack(spacing: 2) {
                                Text("详情")
                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.semibold))
                            }
                            .font(theme.textFont(.caption2, weight: .medium))
                            .foregroundStyle(theme.primary)
                        }
                    }

                    if pass.visitedStationNames.isEmpty {
                        Text("暂未记录到达站点")
                            .font(theme.textFont(.caption2))
                            .foregroundStyle(theme.supportingText.opacity(0.8))
                    } else {
                        let visible = Array(pass.visitedStationNames.prefix(compactPreviewLimit))
                        let overflow = max(0, pass.visitedStationNames.count - visible.count)
                        MetroTagFlowLayout(horizontalSpacing: 5, verticalSpacing: 5) {
                            ForEach(visible, id: \.self) { name in
                                stationPill(name: name)
                            }
                            if overflow > 0 {
                                Text("+\(overflow) 站")
                                    .font(theme.textFont(.caption2, weight: .semibold, monospacedDigits: true))
                                    .foregroundStyle(theme.primary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3.5)
                                    .background(
                                        theme.primaryContainer.opacity(0.75),
                                        in: RoundedRectangle(cornerRadius: theme.isEditorial ? 6 : 999, style: .continuous)
                                    )
                            }
                        }
                    }
                }

                if !pass.note.isEmpty {
                    Text(pass.note)
                        .font(theme.textFont(.caption))
                        .foregroundStyle(theme.supportingText)
                        .lineLimit(2)
                        .padding(.top, 2)
                }
            }
            .padding(15)
        }
        .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius, style: .continuous))
        .themedCard(theme)

        if let onTap {
            Button {
                AppHaptics.lightTap()
                onTap()
            } label: {
                content
                    .contentShape(Rectangle())
            }
            .buttonStyle(ThemedPressStyle())
        } else {
            content
        }
    }

    private var lineColorRibbon: some View {
        Group {
            if riddenLines.isEmpty {
                Rectangle().fill(theme.primary.opacity(theme.isEditorial ? 0.85 : 0.7))
            } else {
                HStack(spacing: 0) {
                    ForEach(riddenLines) { line in
                        Rectangle().fill(line.color)
                    }
                }
            }
        }
    }

    private var outcomeStamp: some View {
        let tint: Color = pass.isBrokenEven ? .green : theme.supportingText
        let text = pass.isBrokenEven
            ? "净省 ¥\(String(format: "%.1f", pass.netSavingsVsPass))"
            : "实乘 \(pass.usedRides) 次"
        return Text(text)
            .font(theme.textFont(.caption2, weight: .bold, monospacedDigits: true))
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                tint.opacity(0.13),
                in: RoundedRectangle(cornerRadius: theme.pillCornerRadius, style: .continuous)
            )
    }

    private func compactMetric(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(theme.textFont(.caption2))
                .foregroundStyle(theme.supportingText)
            Text(value)
                .font(theme.textFont(.caption, weight: .bold, monospacedDigits: true))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .themedInnerContainer(theme, cornerRadius: theme.isEditorial ? 8 : 11)
    }

    private func stationPill(name: String) -> some View {
        let dotColor: Color = {
            if let stID = store.fullMap.stationID(named: name),
               let st = store.fullMap.station(for: stID),
               let firstLine = st.lineIDs.first,
               let line = store.fullMap.line(for: firstLine) {
                return line.color
            }
            return theme.primary
        }()

        return HStack(spacing: 4) {
            Circle()
                .fill(dotColor)
                .frame(width: 6, height: 6)
            Text(name)
                .font(theme.textFont(.caption2, weight: .medium))
                .foregroundStyle(.primary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3.5)
        .background(
            theme.surfaceContainer,
            in: RoundedRectangle(cornerRadius: 3, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .strokeBorder(theme.outlineVariant, lineWidth: 0.85)
        }
    }
}

// MARK: - Archive Current Pass Confirmation & Preview Sheet

struct ArchiveCurrentPassSheet: View {
    @Environment(CommuteStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appTheme) private var theme

    var onArchived: ((ArchivedMetroPass) -> Void)? = nil

    @State private var titleText: String = ""
    @State private var noteText: String = ""
    @State private var resetAfterArchive: Bool = true

    private var previewPass: ArchivedMetroPass {
        let summary = store.purchasedPassSummary()
        let footprint = store.currentPassFootprint()
        let pass = store.purchasedPass
        let defaultTitle = pass.activationDate.formatted(.dateTime.year().month().locale(Locale(identifier: "zh_CN")))
            + " · \(pass.totalRides)次卡"
        let trimmed = titleText.trimmingCharacters(in: .whitespacesAndNewlines)

        return ArchivedMetroPass(
            title: trimmed.isEmpty ? defaultTitle : trimmed,
            note: noteText.trimmingCharacters(in: .whitespacesAndNewlines),
            totalRides: pass.totalRides,
            usedRides: summary.usedRides,
            price: pass.price,
            activationDate: pass.activationDate,
            expirationDate: pass.expirationDate,
            validDays: pass.validDays,
            archivedAt: .now,
            passBusCashCost: summary.passBusCashCost,
            normalMetroTotal: summary.normalMetroTotal,
            normalTotalWithBus: summary.normalTotalWithBus,
            netSavingsVsPass: summary.netSavingsVsPass,
            isBrokenEven: summary.isBrokenEven,
            visitedStationNames: footprint.stationNames,
            riddenLineNames: footprint.lineNames,
            checkedSegmentKeys: footprint.segmentKeys,
            rideLogs: store.rideLogs
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // Live Keepsake Card Preview
                    VStack(alignment: .leading, spacing: 8) {
                        Text("留存纪念卡预览")
                            .font(theme.textFont(.footnote, weight: .semibold))
                            .foregroundStyle(theme.supportingText)
                            .padding(.horizontal, 4)

                        ArchivedPassCardView(pass: previewPass, compactPreviewLimit: 12)
                    }

                    // Title & Memo Form Card
                    VStack(alignment: .leading, spacing: 12) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("卡片标题")
                                .font(theme.textFont(.caption, weight: .semibold))
                                .foregroundStyle(theme.supportingText)
                            TextField("例如：2026年12月 · 张江通勤 45次卡", text: $titleText)
                                .font(theme.textFont(.subheadline))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .themedInnerContainer(theme)
                        }

                        VStack(alignment: .leading, spacing: 5) {
                            Text("备注（可选）")
                                .font(theme.textFont(.caption, weight: .semibold))
                                .foregroundStyle(theme.supportingText)
                            TextField("记录这段次卡的通勤心情或路线变化", text: $noteText)
                                .font(theme.textFont(.subheadline))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .themedInnerContainer(theme)
                        }

                        Divider()

                        Toggle(isOn: $resetAfterArchive) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("归档后重置当前次卡进度")
                                    .font(theme.textFont(.subheadline, weight: .medium))
                                Text("清空当前期乘车记录以便开启新一期次卡（全路网线路打卡与车辆打卡不受影响）")
                                    .font(theme.textFont(.caption2))
                                    .foregroundStyle(theme.supportingText)
                            }
                        }
                    }
                    .padding(16)
                    .themedCard(theme)

                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "info.circle")
                            .font(.caption)
                            .foregroundStyle(theme.primary)
                            .padding(.top, 2)
                        Text("次卡留存卡的到达站点与乘坐线路来源于每次登记的乘车记录，归档后仍可在留存详情中随时点开每条乘车记录进行编辑。")
                            .font(theme.textFont(.caption2))
                            .foregroundStyle(theme.supportingText)
                    }
                    .padding(12)
                    .themedInnerContainer(theme)

                    ThemedPrimaryButton(
                        title: "确认归档留存此卡",
                        icon: "archivebox.fill",
                        height: 40
                    ) {
                        if let saved = store.archiveCurrentPass(
                            customTitle: titleText,
                            note: noteText,
                            resetForNewPass: resetAfterArchive
                        ) {
                            AppHaptics.success()
                            onArchived?(saved)
                        }
                        dismiss()
                    }
                }
                .frame(maxWidth: 680)
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity)
            }
            .themedPageBackground(theme)
            .navigationTitle("归档留存本次次卡")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        AppHaptics.lightTap()
                        dismiss()
                    }
                }
            }
            .onAppear {
                let monthLabel = store.purchasedPass.activationDate.formatted(
                    .dateTime.year().month().locale(Locale(identifier: "zh_CN"))
                )
                titleText = "\(monthLabel) · \(store.purchasedPass.totalRides)次卡"
                resetAfterArchive = store.purchasedPass.isExpired() || store.purchasedPassSummary().remainingRides == 0
            }
        }
    }
}

// MARK: - Archived Pass Detail Sheet

struct ArchivedPassDetailSheet: View {
    @Environment(CommuteStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appTheme) private var theme

    let passID: ArchivedMetroPass.ID

    @State private var isEditingMeta = false
    @State private var editTitle = ""
    @State private var editNote = ""
    @State private var editingArchivedRide: PassRideRecord? = nil
    @State private var confirmingDelete = false

    private var pass: ArchivedMetroPass? {
        store.archivedPasses.first { $0.id == passID }
    }

    var body: some View {
        NavigationStack {
            Group {
                if let pass {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            // Full Keepsake Header Card
                            ArchivedPassCardView(pass: pass, compactPreviewLimit: 999)

                            // Financial Breakdown Card
                            financialSummaryCard(pass: pass)

                            // Ridden Lines with Exact Checked Track Segments
                            if !pass.riddenLineNames.isEmpty {
                                riddenLinesDetailCard(pass: pass)
                            }

                            // Complete Visited Stations Directory
                            visitedStationsDetailCard(pass: pass)

                            // Preserved Ride Logs
                            if !pass.rideLogs.isEmpty {
                                preservedRideLogsCard(pass: pass)
                            }

                            // Edit / Delete Controls
                            VStack(spacing: 10) {
                                if isEditingMeta {
                                    VStack(alignment: .leading, spacing: 10) {
                                        TextField("卡片标题", text: $editTitle)
                                            .font(theme.textFont(.subheadline))
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 9)
                                            .themedInnerContainer(theme)

                                        TextField("备注（可选）", text: $editNote)
                                            .font(theme.textFont(.subheadline))
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 9)
                                            .themedInnerContainer(theme)

                                        HStack(spacing: 10) {
                                            Button("取消") {
                                                AppHaptics.lightTap()
                                                isEditingMeta = false
                                            }
                                            .font(theme.textFont(.subheadline, weight: .medium))
                                            .foregroundStyle(theme.supportingText)
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 9)
                                            .themedInnerContainer(theme)

                                            Button("保存修改") {
                                                store.updateArchivedPass(id: pass.id, title: editTitle, note: editNote)
                                                AppHaptics.success()
                                                isEditingMeta = false
                                            }
                                            .font(theme.textFont(.subheadline, weight: .semibold))
                                            .foregroundStyle(theme.onPrimary)
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 9)
                                            .background(
                                                theme.primary,
                                                in: RoundedRectangle(cornerRadius: theme.innerControlCornerRadius, style: .continuous)
                                            )
                                        }
                                    }
                                    .padding(14)
                                    .themedCard(theme)
                                } else {
                                    HStack(spacing: 10) {
                                        Button {
                                            editTitle = pass.title
                                            editNote = pass.note
                                            AppHaptics.lightTap()
                                            isEditingMeta = true
                                        } label: {
                                            Label("编辑标题与备注", systemImage: "pencil")
                                                .font(theme.textFont(.subheadline, weight: .medium))
                                                .frame(maxWidth: .infinity)
                                                .padding(.vertical, 11)
                                                .themedCard(theme, cornerRadius: theme.innerControlCornerRadius)
                                        }
                                        .buttonStyle(.plain)

                                        Button(role: .destructive) {
                                            AppHaptics.lightTap()
                                            confirmingDelete = true
                                        } label: {
                                            Label("删除留存", systemImage: "trash")
                                                .font(theme.textFont(.subheadline, weight: .medium))
                                                .foregroundStyle(.red)
                                                .padding(.horizontal, 16)
                                                .padding(.vertical, 11)
                                                .themedCard(theme, cornerRadius: theme.innerControlCornerRadius)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: 680)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                        .frame(maxWidth: .infinity)
                    }
                    .themedPageBackground(theme)
                } else {
                    ContentUnavailableView("未找到该留存卡片", systemImage: "ticket")
                }
            }
            .navigationTitle("次卡留存详情")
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
            .confirmationDialog(
                "确认删除这张次卡留存卡片？",
                isPresented: $confirmingDelete,
                titleVisibility: .visible
            ) {
                Button("确认删除", role: .destructive) {
                    store.deleteArchivedPass(id: passID)
                    AppHaptics.lightTap()
                    dismiss()
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("删除后不可恢复，但不会影响全路网线路图打卡与车辆打卡记录。")
            }
            .sheet(item: $editingArchivedRide) { ride in
                ThemedScopeView { _ in
                    EditRideRecordSheet(
                        record: ride,
                        allowDelete: false,
                        onSaveCustom: { updated in
                            store.updateArchivedPassRide(passID: passID, updatedRide: updated)
                        },
                        onSaved: {},
                        onDelete: {}
                    )
                }
            }
        }
    }

    private func financialSummaryCard(pass: ArchivedMetroPass) -> some View {
        let normalDisplay = pass.passBusCashCost > 0.001 ? pass.normalTotalWithBus : pass.normalMetroTotal
        return VStack(alignment: .leading, spacing: 10) {
            Label("账单与回本汇总", systemImage: "yensign.circle.fill")
                .font(theme.textFont(.subheadline, weight: .semibold))

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ThemedMetricTile(
                    title: "次卡乘车花费",
                    value: "¥\(CommuteStore.formatYuan(pass.passTotalWithBus))",
                    subtitle: "次卡 ¥\(CommuteStore.formatYuan(pass.price)) · 公交 ¥\(CommuteStore.formatYuan(pass.passBusCashCost))",
                    tint: .purple
                )
                ThemedMetricTile(
                    title: "同期正常刷卡价",
                    value: "¥\(String(format: "%.1f", normalDisplay))",
                    subtitle: pass.isBrokenEven
                        ? "已回本 · 净省 ¥\(String(format: "%.1f", pass.netSavingsVsPass))"
                        : "未满回本差 ¥\(String(format: "%.1f", max(0, -pass.netSavingsVsPass)))",
                    tint: pass.isBrokenEven ? .green : theme.primary
                )
            }
        }
        .padding(16)
        .themedCard(theme)
    }

    private func riddenLinesDetailCard(pass: ArchivedMetroPass) -> some View {
        let lines = pass.riddenLineNames.compactMap { name in
            store.fullMap.lineID(named: name).flatMap { store.fullMap.line(for: $0) }
        }

        return VStack(alignment: .leading, spacing: 10) {
            Label("乘坐过的线路（\(lines.count) 条）", systemImage: "tram.fill")
                .font(theme.textFont(.subheadline, weight: .semibold))

            MetroTagFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                ForEach(lines) { line in
                    Text(line.name)
                        .font(theme.textFont(.caption, weight: .bold))
                        .foregroundStyle(line.usesDarkForeground ? Color.black : Color.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(line.color, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }
        }
        .padding(16)
        .themedCard(theme)
    }

    private func visitedStationsDetailCard(pass: ArchivedMetroPass) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("到达过的站点（\(pass.visitedStationNames.count) 站）", systemImage: "mappin.and.ellipse")
                .font(theme.textFont(.subheadline, weight: .semibold))

            if pass.visitedStationNames.isEmpty {
                Text("这张次卡留存时未包含到达站点记录。")
                    .font(theme.textFont(.caption))
                    .foregroundStyle(theme.supportingText)
            } else {
                MetroTagFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                    ForEach(pass.visitedStationNames, id: \.self) { name in
                        let lineColors: [Color] = {
                            guard let stID = store.network.stationID(named: name),
                                  let st = store.network.station(for: stID) else { return [theme.primary] }
                            let colors = st.lineIDs.compactMap { store.network.line(for: $0)?.color }
                            return colors.isEmpty ? [theme.primary] : colors
                        }()

                        HStack(spacing: 5) {
                            HStack(spacing: 2) {
                                ForEach(Array(lineColors.prefix(3).enumerated()), id: \.offset) { _, color in
                                    Circle().fill(color).frame(width: 6, height: 6)
                                }
                            }
                            Text(name)
                                .font(theme.textFont(.caption, weight: .medium))
                                .foregroundStyle(.primary)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .themedInnerContainer(theme, cornerRadius: theme.isEditorial ? 7 : 999)
                    }
                }
            }
        }
        .padding(16)
        .themedCard(theme)
    }

    private func preservedRideLogsCard(pass: ArchivedMetroPass) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("本期乘车记录（\(pass.rideLogs.count) 次）", systemImage: "list.bullet.rectangle")
                    .font(theme.textFont(.subheadline, weight: .semibold))
                Spacer()
                Text("点按可编辑线路与经停站")
                    .font(theme.textFont(.caption2))
                    .foregroundStyle(theme.supportingText)
            }

            VStack(spacing: 7) {
                ForEach(pass.rideLogs) { ride in
                    Button {
                        AppHaptics.lightTap()
                        editingArchivedRide = ride
                    } label: {
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text("\(ride.originName) → \(ride.destName)")
                                        .font(theme.textFont(.caption, weight: .semibold))
                                        .foregroundStyle(.primary)
                                    if let badge = ride.busTransferBadge {
                                        Text(badge)
                                            .font(theme.textFont(.caption2, weight: .semibold))
                                            .foregroundStyle(.orange)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1.5)
                                            .background(Color.orange.opacity(0.14), in: Capsule())
                                    }
                                }
                                HStack(spacing: 6) {
                                    Text(ride.date.formatted(.dateTime.month().day().locale(Locale(identifier: "zh_CN"))))
                                        .font(theme.textFont(.caption2, monospacedDigits: true))
                                        .foregroundStyle(theme.supportingText)
                                    if !ride.actualLineNames.isEmpty {
                                        Text(ride.actualLineNames.joined(separator: " → "))
                                            .font(theme.textFont(.caption2, weight: .medium))
                                            .foregroundStyle(theme.primary)
                                            .lineLimit(1)
                                    }
                                    if !ride.viaStationNames.isEmpty {
                                        Text("经 \(ride.viaStationNames.joined(separator: "·"))")
                                            .font(theme.textFont(.caption2))
                                            .foregroundStyle(theme.supportingText)
                                            .lineLimit(1)
                                    }
                                }
                            }
                            Spacer()
                            Text("原价 ¥\(ride.singleFare)")
                                .font(theme.textFont(.caption, weight: .semibold, monospacedDigits: true))
                                .foregroundStyle(theme.supportingText)
                            Image(systemName: "pencil")
                                .font(.caption2)
                                .foregroundStyle(theme.supportingText.opacity(0.7))
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 8)
                        .themedInnerContainer(theme)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(16)
        .themedCard(theme)
    }
}
