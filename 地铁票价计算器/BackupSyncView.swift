import SwiftUI
import UniformTypeIdentifiers

struct BackupSyncView: View {
    @Environment(CommuteStore.self) private var store
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    @State private var localBackup: LoadedBackup?
    @State private var choosingFile = false
    @State private var pendingImportURL: URL?
    @State private var pendingRestore: PendingRestore?
    @State private var toastAt: Date?
    @State private var toastMessage = ""
    @State private var errorMessage: String?
    @State private var confirmingClearQueries = false
    @State private var confirmingClearSnapshots = false

    private struct LoadedBackup {
        let url: URL
        let backup: MetroBackup
        let summary: MetroBackupSummary
    }

    private struct PendingRestore: Identifiable {
        let id = UUID()
        let backup: MetroBackup
        let summary: MetroBackupSummary
        let sourceLabel: String
    }

    var body: some View {
        VStack(spacing: 0) {
            if theme.isFlatChrome {
                FlatTopHeaderBar(title: "备份与跨设备同步", showBack: true, onBack: { dismiss() }) {
                    EmptyView()
                }
            }

            List {
            // Section 1: Offline & Local Storage Status
            Section {
                HStack(spacing: 10) {
                    Label("运行模式", systemImage: "checkmark.shield.fill")
                        .foregroundStyle(.primary)
                    Spacer()
                    Text("完全离线 · 零网络请求")
                        .font(theme.textFont(.caption, weight: .semibold))
                        .foregroundStyle(.green)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Color.green.opacity(0.14), in: Capsule())
                }

                LabeledContent("计价路网数据", value: "\(store.network.lines.count) 条线 · \(store.network.stations.count) 站")
                LabeledContent("全路网探索库", value: "\(store.fullMap.lines.count) 条线 · \(store.fullMap.stations.count) 站")
                LabeledContent("在役车型车号库", value: "\(MetroFleetDatabase.shared.allSeries.count) 型 · \(MetroFleetDatabase.shared.totalTrainCount) 列")

                if let bytes = store.localStorageFileSizeBytes {
                    LabeledContent(
                        "本机数据库体积",
                        value: ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
                    )
                }

                if let savedAt = store.lastSavedAt {
                    LabeledContent("最近自动保存", value: formattedDate(savedAt))
                }
            } header: {
                Text("纯离线与本机存储")
            } footer: {
                Text("所有路网计算、通勤配置、收藏方案与测算记录均保存在本机受保护的 Application Support 沙盒中，不联网、不上传任何数据。")
            }

            // Section 2: Current Local Records & One-Tap Export
            Section {
                LabeledContent(
                    "已购次卡",
                    value: store.purchasedPass.isRegistered
                        ? "\(store.purchasedPass.totalRides)次卡 · ¥\(CommuteStore.formatYuan(store.purchasedPass.price))"
                        : "未登记"
                )
                LabeledContent("已登记乘车记录", value: "\(store.rideLogs.count) 次")
                LabeledContent("线路图打卡路段", value: "\(store.checkedInSegments.count) 段")
                LabeledContent("车辆打卡记录", value: "\(store.trainCheckIns.count) 列")
                LabeledContent("历史次卡留存卡", value: "\(store.archivedPasses.count) 张")
                LabeledContent("测算通勤区间", value: store.passRouteTitle)
                LabeledContent("收藏通勤方案", value: "\(store.savedProfiles.count) 套")
                LabeledContent("近期查票记录", value: "\(store.recentQueries.count) 条")
                LabeledContent("次卡测算记录", value: "\(store.passSnapshots.count) 条")

                Button {
                    exportLocalBackup()
                } label: {
                    Label(
                        localBackup == nil ? "导出备份到「文件」" : "更新本地备份（自动覆盖旧备份）",
                        systemImage: "square.and.arrow.up"
                    )
                    .font(theme.textFont(.body, weight: .medium))
                }
            } header: {
                Text("当前本机记录")
            } footer: {
                Text("固定保存至「文件 → 我的 iPhone → 申通工具箱 → \(MetroBackup.fileName)」。只保留一份最新备份，重新导出会自动覆盖旧文件。")
            }

            // Section 3: Exported Local Backup (Share / AirDrop / Restore)
            if let localBackup {
                Section("已导出的本地备份") {
                    LabeledContent("文件名", value: localBackup.url.lastPathComponent)
                    LabeledContent("导出时间", value: formattedDate(localBackup.summary.exportedAt))
                    if let bytes = localBackup.summary.fileSizeBytes {
                        LabeledContent(
                            "文件大小",
                            value: ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
                        )
                    }

                    Text(localBackup.summary.overviewText)
                        .font(theme.textFont(.footnote))
                        .foregroundStyle(.secondary)

                    ShareLink(item: localBackup.url) {
                        Label("隔空投送或分享给其他设备", systemImage: "paperplane")
                    }

                    Button {
                        AppHaptics.primaryAction()
                        pendingRestore = PendingRestore(
                            backup: localBackup.backup,
                            summary: localBackup.summary,
                            sourceLabel: "本机「文件」中的备份"
                        )
                    } label: {
                        Label("从这份备份恢复", systemImage: "arrow.counterclockwise")
                    }
                }
            }

            // Section 4: Import & Cross-Device Offline Sync
            Section {
                if pendingImportURL != nil {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("正在读取备份文件…")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Button {
                        AppHaptics.lightTap()
                        choosingFile = true
                    } label: {
                        Label("从「文件」导入备份恢复", systemImage: "square.and.arrow.down")
                    }
                }
            } header: {
                Text("导入与跨设备同步")
            } footer: {
                Text("离线多设备同步：先在旧设备导出备份，通过隔空投送（AirDrop）或拷贝到另一台设备的「文件」App（也可存于 iCloud 云盘文件夹），再在新设备选择该 JSON 文件即可恢复全部通勤登记、收藏方案与历史记录。")
            }

            // Section 5: Local Maintenance
            if !store.recentQueries.isEmpty || !store.passSnapshots.isEmpty {
                Section("本机记录清理") {
                    if !store.recentQueries.isEmpty {
                        Button(role: .destructive) {
                            confirmingClearQueries = true
                        } label: {
                            Label("清空近期查票记录（\(store.recentQueries.count) 条）", systemImage: "trash")
                        }
                    }

                    if !store.passSnapshots.isEmpty {
                        Button(role: .destructive) {
                            confirmingClearSnapshots = true
                        } label: {
                            Label("清空次卡测算记录（\(store.passSnapshots.count) 条）", systemImage: "trash")
                        }
                    }
                }
            }
        }
        #if os(iOS)
        .listStyle(.insetGrouped)
        #endif
        .scrollContentBackground(theme.isFlatChrome ? .hidden : .automatic)
        }
        .themedPageBackground(theme)
        .navigationTitle("备份与跨设备同步")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(theme.isFlatChrome ? .hidden : .visible, for: .navigationBar)
        #endif
        .task {
            await refreshLocalBackup()
        }
        .fileImporter(isPresented: $choosingFile, allowedContentTypes: [.json]) { result in
            do {
                pendingImportURL = try result.get()
            } catch let error as CocoaError where error.code == .userCancelled {
                return
            } catch {
                errorMessage = error.localizedDescription
            }
        }
        .task(id: pendingImportURL) {
            guard let url = pendingImportURL else { return }
            await loadExternalBackup(from: url)
        }
        .sheet(item: $pendingRestore) { restore in
            ThemedScopeView { _ in
                MetroBackupRestorePreviewSheet(
                    summary: restore.summary,
                    sourceLabel: restore.sourceLabel
                ) {
                    try store.restoreBackup(restore.backup)
                    AppHaptics.backupDone()
                    showToast("已恢复全部本机记录")
                }
            }
        }
        .confirmationDialog(
            "清空近期查票记录？",
            isPresented: $confirmingClearQueries,
            titleVisibility: .visible
        ) {
            Button("确认清空", role: .destructive) {
                store.clearRecentQueries()
                AppHaptics.lightTap()
                showToast("已清空近期查票记录")
            }
            Button("取消", role: .cancel) {}
        }
        .confirmationDialog(
            "清空次卡测算记录？",
            isPresented: $confirmingClearSnapshots,
            titleVisibility: .visible
        ) {
            Button("确认清空", role: .destructive) {
                store.clearPassSnapshots()
                AppHaptics.lightTap()
                showToast("已清空次卡测算记录")
            }
            Button("取消", role: .cancel) {}
        }
        .alert("操作失败", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("好的", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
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
            try? await Task.sleep(for: .seconds(2.5))
            if !Task.isCancelled && self.toastAt == toastAt {
                self.toastAt = nil
            }
        }
    }

    private func exportLocalBackup() {
        do {
            let summary = try store.exportBackup()
            let targetURL = MetroBackup.defaultURL
            if let loaded = try? MetroBackup.read(from: targetURL) {
                localBackup = LoadedBackup(url: targetURL, backup: loaded.backup, summary: loaded.summary)
            } else {
                let fallback = MetroBackup(
                    formatVersion: MetroBackup.currentFormatVersion,
                    exportedAt: summary.exportedAt,
                    data: store.makePersistedData(timestamp: summary.exportedAt)
                )
                localBackup = LoadedBackup(url: targetURL, backup: fallback, summary: summary)
            }
            AppHaptics.backupDone()
            showToast("已导出并覆盖本地备份")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func refreshLocalBackup() async {
        let url = MetroBackup.defaultURL
        guard FileManager.default.fileExists(atPath: url.path) else {
            localBackup = nil
            return
        }
        do {
            let raw = try await Self.readRawBackup(from: url)
            try Task.checkCancellation()
            let decoded = try MetroBackup.decode(raw)
            localBackup = LoadedBackup(url: url, backup: decoded.backup, summary: decoded.summary)
        } catch {
            localBackup = nil
        }
    }

    private func loadExternalBackup(from url: URL) async {
        defer { pendingImportURL = nil }
        do {
            let raw = try await Self.readRawBackup(from: url)
            try Task.checkCancellation()
            let decoded = try MetroBackup.decode(raw)
            pendingRestore = PendingRestore(
                backup: decoded.backup,
                summary: decoded.summary,
                sourceLabel: url.lastPathComponent
            )
        } catch is CancellationError {
            return
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @concurrent
    private nonisolated static func readRawBackup(from url: URL) async throws -> Data {
        try MetroBackup.readData(from: url)
    }

    private func formattedDate(_ date: Date) -> String {
        date.formatted(.dateTime.year().month().day().hour().minute().locale(Locale(identifier: "zh_CN")))
    }

    private func showToast(_ message: String) {
        toastMessage = message
        toastAt = .now
    }
}

// MARK: - Restore Preview Sheet

private struct MetroBackupRestorePreviewSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appTheme) private var theme
    @State private var errorMessage: String?

    let summary: MetroBackupSummary
    let sourceLabel: String
    let onConfirm: () throws -> Void

    var body: some View {
        NavigationStack {
            List {
                Section("备份来源") {
                    LabeledContent("文件", value: sourceLabel)
                    LabeledContent(
                        "导出时间",
                        value: summary.exportedAt.formatted(
                            .dateTime.year().month().day().hour().minute().locale(Locale(identifier: "zh_CN"))
                        )
                    )
                    if let bytes = summary.fileSizeBytes {
                        LabeledContent(
                            "大小",
                            value: ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
                        )
                    }
                }

                Section {
                    LabeledContent("已购次卡信息", value: summary.purchasedPassText)
                    LabeledContent("已登记乘车记录", value: "\(summary.rideLogCount) 次")
                    LabeledContent("线路图打卡路段", value: "\(summary.checkedSegmentCount) 段")
                    LabeledContent("车辆打卡记录", value: "\(summary.trainCheckInCount) 列")
                    LabeledContent("历史次卡留存卡", value: "\(summary.archivedPassCount) 张")
                    LabeledContent("测算通勤区间", value: summary.commuteRouteText)
                    LabeledContent("收藏通勤方案", value: "\(summary.savedProfileCount) 套")
                    LabeledContent("近期查票记录", value: "\(summary.recentQueryCount) 条")
                    LabeledContent("次卡测算记录", value: "\(summary.passSnapshotCount) 条")
                } header: {
                    Text("将恢复的内容")
                } footer: {
                    Text("确认恢复后，将使用这份备份完整覆盖当前设备上的全部通勤登记、收藏方案与历史记录。如需保留当前设备记录，请先导出备份。")
                }

                Section {
                    Button(role: .destructive) {
                        do {
                            try onConfirm()
                            dismiss()
                        } catch {
                            errorMessage = error.localizedDescription
                        }
                    } label: {
                        Text("确认覆盖并恢复")
                            .frame(maxWidth: .infinity)
                            .font(theme.textFont(.body, weight: .semibold))
                    }
                }
            }
            #if os(iOS)
            .listStyle(.insetGrouped)
            #endif
            .scrollContentBackground(theme.isFlatChrome ? .hidden : .automatic)
            .themedPageBackground(theme)
            .navigationTitle("恢复预览")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
            .alert("恢复失败", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("好的", role: .cancel) { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }
}
