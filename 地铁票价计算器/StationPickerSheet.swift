import SwiftUI

struct StationPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appTheme) private var theme

    let title: String
    let selectedStationID: Int
    let onSelect: (Int) -> Void

    @State private var query = ""
    @State private var selectedLineID: Int? = nil

    private let network = MetroNetwork.shared

    private var filteredStations: [MetroStation] {
        network.searchStations(query: query, lineID: selectedLineID)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                lineFilterBar
                    .padding(.vertical, 10)
                    .background(RelayMosaicBackground(theme: theme))

                List {
                    Section {
                        if filteredStations.isEmpty {
                            ContentUnavailableView.search(text: query)
                        } else {
                            ForEach(filteredStations) { station in
                                Button {
                                    AppHaptics.selection()
                                    onSelect(station.id)
                                    dismiss()
                                } label: {
                                    HStack(spacing: 12) {
                                        VStack(alignment: .leading, spacing: 2) {
                                            HStack(spacing: 6) {
                                                Text(station.name)
                                                    .font(theme.textFont(.body, weight: station.id == selectedStationID ? .semibold : .regular))
                                                    .foregroundStyle(.primary)
                                                if station.id == selectedStationID {
                                                    Image(systemName: "checkmark.circle.fill")
                                                        .font(.subheadline)
                                                        .foregroundStyle(.tint)
                                                }
                                            }
                                            Text("\(station.initials.uppercased()) · \(station.fullPinyin)")
                                                .font(theme.textFont(.caption))
                                                .foregroundStyle(.secondary)
                                        }

                                        Spacer(minLength: 8)

                                        HStack(spacing: 4) {
                                            ForEach(station.lineIDs, id: \.self) { lid in
                                                if let line = network.line(for: lid) {
                                                    LineBadgePill(line: line, compact: true)
                                                }
                                            }
                                        }
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    } header: {
                        if let lid = selectedLineID, let line = network.line(for: lid) {
                            Text("\(line.name) · 共 \(filteredStations.count) 站\(query.isEmpty ? "（按线路顺序）" : "")")
                        } else if query.isEmpty {
                            Text("全网 \(network.stations.count) 站（优先显示换乘枢纽）")
                        } else {
                            Text("匹配 \(filteredStations.count) 站")
                        }
                    }
                }
                #if os(iOS)
                .listStyle(.insetGrouped)
                #endif
                .scrollContentBackground(theme.isFlatChrome ? .hidden : .automatic)
                .themedPageBackground(theme)
            }
            .navigationTitle(title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .searchable(text: $query, placement: .automatic, prompt: "输入站名、全拼或首字母（如 rmgc / zjgk）")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") {
                        AppHaptics.lightTap()
                        dismiss()
                    }
                }
            }
        }
    }

    private var lineFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                lineChip(title: "全部", isSelected: selectedLineID == nil, color: theme.primary, darkText: false) {
                    AppHaptics.selection()
                    withAnimation(.snappy(duration: 0.22)) {
                        selectedLineID = nil
                    }
                }

                ForEach(network.lines) { line in
                    lineChip(
                        title: line.shortName,
                        isSelected: selectedLineID == line.id,
                        color: line.color,
                        darkText: line.usesDarkForeground
                    ) {
                        AppHaptics.selection()
                        withAnimation(.snappy(duration: 0.22)) {
                            selectedLineID = (selectedLineID == line.id) ? nil : line.id
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
        }
    }

    @ViewBuilder
    private func lineChip(
        title: String,
        isSelected: Bool,
        color: Color,
        darkText: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(theme.textFont(.caption, weight: isSelected ? .bold : .semibold))
                .foregroundStyle(isSelected ? (darkText ? Color.black : Color.white) : .primary)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(
                    isSelected ? color : theme.card,
                    in: RoundedRectangle(cornerRadius: 3, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .strokeBorder(isSelected ? theme.panelFrame : theme.outlineVariant, lineWidth: isSelected ? 1.2 : 0.9)
                }
        }
        .buttonStyle(.plain)
    }
}

struct LineBadgePill: View {
    @Environment(\.appTheme) private var theme

    let line: MetroLineInfo
    var compact: Bool = false

    var body: some View {
        Text(compact ? line.shortName : line.name)
            .font(theme.textFont(.caption2, weight: .bold))
            .foregroundStyle(line.usesDarkForeground ? Color.black : Color.white)
            .padding(.horizontal, compact ? 6 : 8)
            .padding(.vertical, 2.5)
            .background(line.color, in: RoundedRectangle(cornerRadius: 2.5, style: .continuous))
    }
}
