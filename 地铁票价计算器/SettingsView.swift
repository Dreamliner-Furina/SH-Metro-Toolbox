import SwiftUI

struct SettingsView: View {
    @Environment(CommuteStore.self) private var store
    @Environment(\.appTheme) private var theme

    var onClose: (() -> Void)? = nil

    @State private var showingPolicy = false

    private var prefs: AppPreferences { store.preferences }

    private var colorSchemeBinding: Binding<AppColorSchemeMode> {
        Binding(
            get: { store.preferences.colorScheme },
            set: { mode in
                guard store.preferences.colorScheme != mode else { return }
                AppHaptics.selection()
                store.updatePreferences { $0.colorScheme = mode }
                AppAppearanceManager.apply(mode)
            }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            FlatTopHeaderBar(title: "外观与设置") {
                if let onClose {
                    ThemedSmallPillButton(title: "完成") {
                        AppHaptics.lightTap()
                        onClose()
                    }
                }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    consolePreviewCard

                    sectionBlock("面板信号配色") {
                        relayPalettePicker
                            .padding(14)
                            .themedCard(theme)
                    }

                    sectionBlock("方格底纹浓度") {
                        gridStyleSelector
                            .padding(5)
                            .themedCard(theme)
                    }

                    sectionBlock("外观模式") {
                        colorSchemeSelector
                            .padding(5)
                            .themedCard(theme)
                    }

                    sectionBlock("数据与规则") {
                        VStack(spacing: 0) {
                            NavigationLink {
                                BackupSyncView()
                            } label: {
                                consoleNavRow(
                                    icon: "externaldrive",
                                    title: "本机备份与跨设备同步",
                                    subtitle: "单文件导出至「文件」，支持隔空投送离线同步"
                                )
                            }
                            .buttonStyle(.plain)

                            Rectangle()
                                .fill(theme.outlineVariant)
                                .frame(height: 0.85)
                                .padding(.leading, 56)

                            Button {
                                AppHaptics.lightTap()
                                showingPolicy = true
                            } label: {
                                consoleNavRow(
                                    icon: "info.circle",
                                    title: "2026 官方票价与次卡规则",
                                    subtitle: "阶梯票价、4 档次卡、满 90 元 9 折与公交换乘"
                                )
                            }
                            .buttonStyle(.plain)
                        }
                        .themedCard(theme)
                    }

                    let appVersion = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0.0"
                    Text("申通工具箱 v\(appVersion) · 24 线全路网 · 57 款在役车型 · 100% 离线")
                        .font(theme.textFont(.caption2))
                        .foregroundStyle(theme.supportingText)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.top, 2)
                }
                .frame(maxWidth: 680)
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity)
            }
        }
        .themedPageBackground(theme)
        .navigationTitle("外观与设置")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .navigationBar)
        #endif
        .sheet(isPresented: $showingPolicy) {
            ThemedScopeView { _ in
                PolicySheetView()
            }
        }
    }

    // MARK: - Live Relay Console Plaque Preview

    private var consolePreviewCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 8) {
                RelayIndicatorLamp(isLit: true, color: theme.lampColor, size: 8)
                Text("上海地铁继电调度台风格")
                    .font(theme.displayFont(size: 17, weight: .bold))
                    .foregroundStyle(.primary)
                Spacer(minLength: 4)
                Text(prefs.relayPalette.codeLabel)
                    .font(theme.textFont(.caption2, weight: .bold))
                    .foregroundStyle(theme.onPrimaryContainer)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(theme.primaryContainer, in: RoundedRectangle(cornerRadius: 3, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .strokeBorder(theme.panelFrame.opacity(0.65), lineWidth: 0.9)
                    }
            }

            // Miniature Domino-67 station plaque + track rail preview
            VStack(spacing: 8) {
                HStack(spacing: 10) {
                    VStack(spacing: 2) {
                        Text("屏蔽门")
                            .font(theme.textFont(size: 10, weight: .regular))
                            .foregroundStyle(theme.supportingText)
                        RelayIndicatorLamp(isLit: false, color: theme.lampColor, size: 8)
                    }
                    .frame(width: 48)

                    VStack(spacing: 2) {
                        Text("申通工具箱")
                            .font(theme.displayFont(size: 15, weight: .bold))
                            .foregroundStyle(.primary)
                        Text("N12-1204G · 11Z1")
                            .font(theme.textFont(.caption2, weight: .medium))
                            .foregroundStyle(theme.supportingText)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(theme.card, in: RoundedRectangle(cornerRadius: 2, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .strokeBorder(theme.panelFrame, lineWidth: 1.35)
                    }

                    VStack(spacing: 2) {
                        Text("开通")
                            .font(theme.textFont(size: 10, weight: .regular))
                            .foregroundStyle(theme.supportingText)
                        RelayIndicatorLamp(isLit: true, color: theme.lampColor, size: 8)
                    }
                    .frame(width: 48)
                }

                RelayTrackProgressBar(progress: 0.65, fillColor: theme.lampColor, slots: 6)
            }
            .padding(10)
            .background(RelayMosaicBackground(theme: theme, tileSize: 22))
            .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .strokeBorder(theme.panelFrame, lineWidth: 1.1)
            }

            Text("中文字形：控制盘体二代工业修订八版（Panel12RelayIndustrialR8）· 英文与编号：开源 D-DIN（DIN 1451）")
                .font(theme.textFont(.caption2))
                .foregroundStyle(theme.supportingText)
        }
        .padding(14)
        .themedCard(theme)
    }

    // MARK: - Controls

    private var relayPalettePicker: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 8)], spacing: 8) {
            ForEach(RelayAccentPalette.allCases) { palette in
                let selected = prefs.relayPalette == palette
                Button {
                    if !selected {
                        AppHaptics.styleSwitch()
                        store.updatePreferences { $0.relayPalette = palette }
                    } else {
                        AppHaptics.lightTap()
                    }
                } label: {
                    VStack(spacing: 6) {
                        HStack(spacing: 6) {
                            RelayIndicatorLamp(isLit: selected, color: palette.lampColor, size: 7)
                            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                                .fill(palette.swatchColor)
                                .frame(width: 20, height: 11)
                                .overlay {
                                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                                        .strokeBorder(theme.panelFrame, lineWidth: 0.9)
                                }
                        }

                        Text(palette.title)
                            .font(theme.textFont(.caption, weight: selected ? .bold : .regular))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .padding(.horizontal, 6)
                    .background(
                        selected ? palette.primaryContainerColor : theme.surfaceContainer,
                        in: RoundedRectangle(cornerRadius: 3, style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .strokeBorder(
                                selected ? theme.panelFrame : theme.outlineVariant,
                                lineWidth: selected ? 1.5 : 0.9
                            )
                    }
                }
                .buttonStyle(ThemedPressStyle())
            }
        }
    }

    private var gridStyleSelector: some View {
        HStack(spacing: 5) {
            ForEach(RelayGridStyle.allCases) { style in
                let selected = prefs.gridStyle == style
                Button {
                    guard prefs.gridStyle != style else { return }
                    AppHaptics.selection()
                    store.updatePreferences { $0.gridStyle = style }
                } label: {
                    Text(style.title)
                        .font(theme.textFont(.subheadline, weight: selected ? .bold : .regular))
                        .foregroundStyle(selected ? theme.onPrimary : .primary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(
                            selected ? theme.primary : Color.clear,
                            in: RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                        )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var colorSchemeSelector: some View {
        HStack(spacing: 5) {
            ForEach(AppColorSchemeMode.allCases) { mode in
                let selected = prefs.colorScheme == mode
                Button {
                    colorSchemeBinding.wrappedValue = mode
                } label: {
                    Text(mode.title)
                        .font(theme.textFont(.subheadline, weight: selected ? .bold : .regular))
                        .foregroundStyle(selected ? theme.onPrimary : .primary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(
                            selected ? theme.primary : Color.clear,
                            in: RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                        )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func sectionBlock<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Rectangle()
                    .fill(theme.panelFrame)
                    .frame(width: 6, height: 6)
                Text(title)
                    .font(theme.textFont(.footnote, weight: .bold))
                    .foregroundStyle(.primary)
            }
            .padding(.horizontal, 2)
            content()
        }
    }

    private func consoleNavRow(icon: String, title: String, subtitle: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 34, height: 34)
                .background(
                    theme.surfaceContainer,
                    in: RoundedRectangle(cornerRadius: 3, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .strokeBorder(theme.panelFrame.opacity(0.75), lineWidth: 1)
                }

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(theme.textFont(.subheadline, weight: .semibold))
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(theme.textFont(.caption))
                    .foregroundStyle(theme.supportingText)
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(theme.supportingText)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }
}
