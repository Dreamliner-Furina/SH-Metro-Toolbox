import Foundation

// MARK: - Relay Dispatch Console Appearance Preferences

enum AppDesignStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case dispatchPanel = "dispatchPanel"

    var id: Self { self }

    var title: String { "继电调度台" }

    var tagline: String { "浅米色马赛克拼块底板、蚀刻线框与控制盘体工业字形" }

    init(from decoder: Decoder) throws {
        // Safely migrate any legacy saved style ("apple" / "google" / "guYuhe") to dispatchPanel
        self = .dispatchPanel
    }
}

enum AppColorSchemeMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case light = "light"
    case dark = "dark"
    case system = "system"

    var id: Self { self }

    var title: String {
        switch self {
        case .light: "浅米色日间"
        case .dark: "夜间值班"
        case .system: "跟随系统"
        }
    }
}

enum RelayAccentPalette: String, Codable, CaseIterable, Identifiable, Sendable {
    case relayBlack = "relayBlack"
    case signalRed = "signalRed"
    case signalGreen = "signalGreen"
    case signalAmber = "signalAmber"
    case signalBlue = "signalBlue"
    case maglevTeal = "maglevTeal"

    var id: Self { self }

    var title: String {
        switch self {
        case .relayBlack: "继电炭黑"
        case .signalRed: "1号线红"
        case .signalGreen: "开通绿灯"
        case .signalAmber: "限速琥珀"
        case .signalBlue: "调度蓝墨"
        case .maglevTeal: "磁浮信号青"
        }
    }

    var codeLabel: String {
        switch self {
        case .relayBlack: "REL-00"
        case .signalRed: "SIG-01"
        case .signalGreen: "SIG-02"
        case .signalAmber: "LIM-11"
        case .signalBlue: "CTL-08"
        case .maglevTeal: "MAG-01"
        }
    }
}

enum RelayGridStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case standard = "standard"
    case subtle = "subtle"

    var id: Self { self }

    var title: String {
        switch self {
        case .standard: "标准马赛克"
        case .subtle: "柔和方格"
        }
    }
}

struct AppPreferences: Codable, Equatable, Sendable {
    var designStyle: AppDesignStyle = .dispatchPanel
    var colorScheme: AppColorSchemeMode = .light
    var relayPalette: RelayAccentPalette = .relayBlack
    var gridStyle: RelayGridStyle = .standard

    init(
        designStyle: AppDesignStyle = .dispatchPanel,
        colorScheme: AppColorSchemeMode = .light,
        relayPalette: RelayAccentPalette = .relayBlack,
        gridStyle: RelayGridStyle = .standard
    ) {
        self.designStyle = designStyle
        self.colorScheme = colorScheme
        self.relayPalette = relayPalette
        self.gridStyle = gridStyle
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        designStyle = (try? c.decodeIfPresent(AppDesignStyle.self, forKey: .designStyle)) ?? .dispatchPanel
        let decodedPalette = try? c.decodeIfPresent(RelayAccentPalette.self, forKey: .relayPalette)
        if let decodedPalette {
            relayPalette = decodedPalette
            colorScheme = (try? c.decodeIfPresent(AppColorSchemeMode.self, forKey: .colorScheme)) ?? .light
        } else {
            // Migrating from pre-dispatch-console preferences: land directly on iconic light-beige console
            relayPalette = .relayBlack
            colorScheme = .light
        }
        gridStyle = (try? c.decodeIfPresent(RelayGridStyle.self, forKey: .gridStyle)) ?? .standard
    }
}

// MARK: - Purchased Pass & Logged Rides

struct PurchasedMetroPass: Codable, Equatable, Sendable {
    var isRegistered: Bool = false
    var totalRides: Int = 45
    var price: Double = 210
    var activationDate: Date = .now
    var validDays: Int = 30

    var expirationDate: Date {
        let cal = Calendar.current
        let start = cal.startOfDay(for: activationDate)
        return cal.date(byAdding: .day, value: max(1, validDays) - 1, to: start) ?? activationDate
    }

    func daysUntilActivation(asOf now: Date = .now) -> Int {
        let cal = Calendar.current
        let startAct = cal.startOfDay(for: activationDate)
        let startNow = cal.startOfDay(for: now)
        let diff = cal.dateComponents([.day], from: startAct, to: startNow).day ?? 0
        return max(0, -diff)
    }

    func remainingDays(asOf now: Date = .now) -> Int {
        let cal = Calendar.current
        let startAct = cal.startOfDay(for: activationDate)
        let startNow = cal.startOfDay(for: now)
        let diff = cal.dateComponents([.day], from: startAct, to: startNow).day ?? 0
        if diff < 0 {
            return max(1, validDays)
        }
        return max(0, max(1, validDays) - diff)
    }

    func isExpired(asOf now: Date = .now) -> Bool {
        isRegistered && remainingDays(asOf: now) == 0
    }

    func statusText(asOf now: Date = .now) -> String {
        guard isRegistered else { return "待登记" }
        let until = daysUntilActivation(asOf: now)
        if until > 0 { return "\(until)天后生效" }
        let rem = remainingDays(asOf: now)
        if rem == 0 { return "已过期" }
        return "生效中"
    }

    static func suggestedPrice(for rides: Int) -> Double {
        switch rides {
        case 35: return 190
        case 45: return 210
        case 60: return 270
        case 90: return 390
        default: return max(1, Double(rides) * 4.5).rounded()
        }
    }
}

struct PassRideRecord: Identifiable, Codable, Equatable, Sendable {
    var id: UUID = UUID()
    var date: Date = .now
    var originName: String
    var destName: String
    var singleFare: Int
    var hasBusBefore: Bool = false
    var hasBusAfter: Bool = false
    var busFare: Double = 2.0
    /// Actual lines ridden on this trip (editable by user for pass keepsake cards).
    var actualLineNames: [String] = []
    /// Optional transfer or intermediate stations passed through (editable by user).
    var viaStationNames: [String] = []

    init(
        id: UUID = UUID(),
        date: Date = .now,
        originName: String,
        destName: String,
        singleFare: Int,
        hasBusBefore: Bool = false,
        hasBusAfter: Bool = false,
        busFare: Double = 2.0,
        actualLineNames: [String] = [],
        viaStationNames: [String] = []
    ) {
        self.id = id
        self.date = date
        self.originName = originName
        self.destName = destName
        self.singleFare = singleFare
        self.hasBusBefore = hasBusBefore
        self.hasBusAfter = hasBusAfter
        self.busFare = busFare
        self.actualLineNames = actualLineNames
        self.viaStationNames = viaStationNames
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        date = try c.decodeIfPresent(Date.self, forKey: .date) ?? .now
        originName = try c.decode(String.self, forKey: .originName)
        destName = try c.decode(String.self, forKey: .destName)
        singleFare = try c.decode(Int.self, forKey: .singleFare)
        hasBusBefore = try c.decodeIfPresent(Bool.self, forKey: .hasBusBefore) ?? false
        hasBusAfter = try c.decodeIfPresent(Bool.self, forKey: .hasBusAfter) ?? false
        busFare = try c.decodeIfPresent(Double.self, forKey: .busFare) ?? 2.0
        actualLineNames = try c.decodeIfPresent([String].self, forKey: .actualLineNames) ?? []
        viaStationNames = try c.decodeIfPresent([String].self, forKey: .viaStationNames) ?? []
    }

    var busSegmentCount: Int {
        (hasBusBefore ? 1 : 0) + (hasBusAfter ? 1 : 0)
    }

    var busTransferBadge: String? {
        switch (hasBusBefore, hasBusAfter) {
        case (true, true):
            return "前后公交 -¥2"
        case (true, false):
            return "前段公交 -¥1"
        case (false, true):
            return "后段公交 -¥1"
        case (false, false):
            return nil
        }
    }
}

// MARK: - Rolling Stock / Train Number Check-In Record

struct TrainCheckInRecord: Identifiable, Codable, Equatable, Sendable {
    var trainNumber: String
    var modelCode: String
    var lineName: String
    var rideCount: Int = 1
    var firstRiddenAt: Date = .now
    var lastRiddenAt: Date = .now
    var note: String = ""

    var id: String { trainNumber }
}

// MARK: - Archived (Expired / Completed) Pass Keepsake Card

struct ArchivedMetroPass: Identifiable, Codable, Equatable, Sendable {
    var id: UUID = UUID()
    var title: String
    var note: String = ""
    var totalRides: Int
    var usedRides: Int
    var price: Double
    var activationDate: Date
    var expirationDate: Date
    var validDays: Int
    var archivedAt: Date = .now

    var passBusCashCost: Double
    var normalMetroTotal: Double
    var normalTotalWithBus: Double
    var netSavingsVsPass: Double
    var isBrokenEven: Bool

    /// Stations visited during this pass (manual map check-ins ∪ logged ride origin/dest stations).
    var visitedStationNames: [String]
    /// Metro lines ridden during this pass (manual map check-ins + direct same-line logged rides).
    var riddenLineNames: [String]
    /// Exact canonical segment keys checked in during this pass.
    var checkedSegmentKeys: [String]
    /// Logged rides preserved with this archived pass.
    var rideLogs: [PassRideRecord]

    var passTotalWithBus: Double { price + passBusCashCost }

    var periodText: String {
        let cal = Calendar.current
        let s = cal.dateComponents([.year, .month, .day], from: activationDate)
        let e = cal.dateComponents([.year, .month, .day], from: expirationDate)
        let sStr = String(format: "%04d.%02d.%02d", s.year ?? 2026, s.month ?? 1, s.day ?? 1)
        if s.year == e.year {
            let eStr = String(format: "%02d.%02d", e.month ?? 1, e.day ?? 1)
            return "\(sStr) – \(eStr)"
        }
        let eStr = String(format: "%04d.%02d.%02d", e.year ?? 2026, e.month ?? 1, e.day ?? 1)
        return "\(sStr) – \(eStr)"
    }

    func checkedDistanceKm(in network: MetroNetwork) -> Double {
        checkedSegmentKeys.reduce(0.0) { sum, key in
            sum + (network.segmentByKey[key]?.distanceKm ?? 0)
        }
    }
}

// MARK: - Local Persisted Records

struct SavedCommuteProfile: Identifiable, Codable, Equatable, Sendable {
    var id: UUID = UUID()
    var name: String
    var passInputMode: PassInputMode
    var passOriginName: String
    var passDestName: String
    var passFareOffset: Int
    var manualFare: Double
    var monthlyRides: Int
    var overflowStrategy: OverflowStrategy
    var busMode: BusTransferMode
    var busPerTrip: Double
    var busMonthlyCount: Int
    var busFare: Double
    var updatedAt: Date = .now

    var routeLabel: String {
        switch passInputMode {
        case .station:
            return "\(passOriginName) ↔ \(passDestName)"
        case .manual:
            return "自定义均价 ¥\(CommuteStore.formatYuan(manualFare))"
        }
    }

    var busShortLabel: String {
        switch busMode {
        case .none:
            return "无公交"
        case .perTrip:
            return busPerTrip >= 2 ? "往返公交接驳" : "单程公交接驳"
        case .monthly:
            return "月换乘 \(busMonthlyCount) 次"
        }
    }
}

struct RecentFareQuery: Identifiable, Codable, Equatable, Sendable {
    var id: UUID = UUID()
    var originName: String
    var destName: String
    var fareOffset: Int = 0
    var queriedAt: Date = .now

    var routeKey: String {
        "\(originName)|\(destName)"
    }
}

struct MonthlyPassSnapshot: Identifiable, Codable, Equatable, Sendable {
    var id: UUID = UUID()
    var title: String
    var routeSummary: String
    var baseFare: Double
    var monthlyRides: Int
    var busSummary: String
    var bestPlanTitle: String
    var bestCost: Double
    var regularCost: Double
    var savings: Double
    var createdAt: Date = .now
}

struct MetroPersistedData: Codable, Equatable, Sendable {
    var calcOriginName: String = "人民广场"
    var calcDestName: String = "张江高科"
    var calcFareOffset: Int = 0

    var passInputMode: PassInputMode = .station
    var passOriginName: String = "人民广场"
    var passDestName: String = "张江高科"
    var passFareOffset: Int = 0
    var manualFare: Double = 6.0
    var monthlyRides: Int = 44
    var overflowStrategy: OverflowStrategy = .regular

    var busMode: BusTransferMode = .none
    var busPerTrip: Double = 1.0
    var busMonthlyCount: Int = 44
    var busFare: Double = 2.0

    var savedProfiles: [SavedCommuteProfile] = []
    var recentQueries: [RecentFareQuery] = []
    var passSnapshots: [MonthlyPassSnapshot] = []
    var purchasedPass: PurchasedMetroPass = PurchasedMetroPass()
    var rideLogs: [PassRideRecord] = []
    var checkedInSegments: [String] = []
    var currentPassCheckedSegments: [String] = []
    var archivedPasses: [ArchivedMetroPass] = []
    var trainCheckIns: [TrainCheckInRecord] = []
    var preferences: AppPreferences = AppPreferences()
    var lastSavedAt: Date? = nil

    init(
        calcOriginName: String = "人民广场",
        calcDestName: String = "张江高科",
        calcFareOffset: Int = 0,
        passInputMode: PassInputMode = .station,
        passOriginName: String = "人民广场",
        passDestName: String = "张江高科",
        passFareOffset: Int = 0,
        manualFare: Double = 6.0,
        monthlyRides: Int = 44,
        overflowStrategy: OverflowStrategy = .regular,
        busMode: BusTransferMode = .none,
        busPerTrip: Double = 1.0,
        busMonthlyCount: Int = 44,
        busFare: Double = 2.0,
        savedProfiles: [SavedCommuteProfile] = [],
        recentQueries: [RecentFareQuery] = [],
        passSnapshots: [MonthlyPassSnapshot] = [],
        purchasedPass: PurchasedMetroPass = PurchasedMetroPass(),
        rideLogs: [PassRideRecord] = [],
        checkedInSegments: [String] = [],
        currentPassCheckedSegments: [String] = [],
        archivedPasses: [ArchivedMetroPass] = [],
        trainCheckIns: [TrainCheckInRecord] = [],
        preferences: AppPreferences = AppPreferences(),
        lastSavedAt: Date? = nil
    ) {
        self.calcOriginName = calcOriginName
        self.calcDestName = calcDestName
        self.calcFareOffset = calcFareOffset
        self.passInputMode = passInputMode
        self.passOriginName = passOriginName
        self.passDestName = passDestName
        self.passFareOffset = passFareOffset
        self.manualFare = manualFare
        self.monthlyRides = monthlyRides
        self.overflowStrategy = overflowStrategy
        self.busMode = busMode
        self.busPerTrip = busPerTrip
        self.busMonthlyCount = busMonthlyCount
        self.busFare = busFare
        self.savedProfiles = savedProfiles
        self.recentQueries = recentQueries
        self.passSnapshots = passSnapshots
        self.purchasedPass = purchasedPass
        self.rideLogs = rideLogs
        self.checkedInSegments = checkedInSegments
        self.currentPassCheckedSegments = currentPassCheckedSegments
        self.archivedPasses = archivedPasses
        self.trainCheckIns = trainCheckIns
        self.preferences = preferences
        self.lastSavedAt = lastSavedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        calcOriginName = try c.decodeIfPresent(String.self, forKey: .calcOriginName) ?? "人民广场"
        calcDestName = try c.decodeIfPresent(String.self, forKey: .calcDestName) ?? "张江高科"
        calcFareOffset = try c.decodeIfPresent(Int.self, forKey: .calcFareOffset) ?? 0
        passInputMode = try c.decodeIfPresent(PassInputMode.self, forKey: .passInputMode) ?? .station
        passOriginName = try c.decodeIfPresent(String.self, forKey: .passOriginName) ?? "人民广场"
        passDestName = try c.decodeIfPresent(String.self, forKey: .passDestName) ?? "张江高科"
        passFareOffset = try c.decodeIfPresent(Int.self, forKey: .passFareOffset) ?? 0
        manualFare = try c.decodeIfPresent(Double.self, forKey: .manualFare) ?? 6.0
        monthlyRides = try c.decodeIfPresent(Int.self, forKey: .monthlyRides) ?? 44
        overflowStrategy = try c.decodeIfPresent(OverflowStrategy.self, forKey: .overflowStrategy) ?? .regular
        busMode = try c.decodeIfPresent(BusTransferMode.self, forKey: .busMode) ?? .none
        busPerTrip = try c.decodeIfPresent(Double.self, forKey: .busPerTrip) ?? 1.0
        busMonthlyCount = try c.decodeIfPresent(Int.self, forKey: .busMonthlyCount) ?? 44
        busFare = try c.decodeIfPresent(Double.self, forKey: .busFare) ?? 2.0
        savedProfiles = try c.decodeIfPresent([SavedCommuteProfile].self, forKey: .savedProfiles) ?? []
        recentQueries = try c.decodeIfPresent([RecentFareQuery].self, forKey: .recentQueries) ?? []
        passSnapshots = try c.decodeIfPresent([MonthlyPassSnapshot].self, forKey: .passSnapshots) ?? []
        purchasedPass = try c.decodeIfPresent(PurchasedMetroPass.self, forKey: .purchasedPass) ?? PurchasedMetroPass()
        rideLogs = try c.decodeIfPresent([PassRideRecord].self, forKey: .rideLogs) ?? []
        checkedInSegments = try c.decodeIfPresent([String].self, forKey: .checkedInSegments) ?? []
        currentPassCheckedSegments = try c.decodeIfPresent([String].self, forKey: .currentPassCheckedSegments) ?? []
        archivedPasses = try c.decodeIfPresent([ArchivedMetroPass].self, forKey: .archivedPasses) ?? []
        trainCheckIns = try c.decodeIfPresent([TrainCheckInRecord].self, forKey: .trainCheckIns) ?? []
        preferences = try c.decodeIfPresent(AppPreferences.self, forKey: .preferences) ?? AppPreferences()
        lastSavedAt = try c.decodeIfPresent(Date.self, forKey: .lastSavedAt)
    }
}

// MARK: - Single-File Offline Backup & Cross-Device Sync

struct MetroBackup: Codable, Equatable, Sendable {
    nonisolated static let currentFormatVersion = 1
    nonisolated static let fileName = "申通工具箱备份.json"
    private nonisolated static let maximumBytes = 10_000_000

    let formatVersion: Int
    let exportedAt: Date
    let data: MetroPersistedData

    nonisolated static var defaultURL: URL {
        URL.documentsDirectory.appendingPathComponent(fileName)
    }

    nonisolated static var localStorageURL: URL {
        URL.applicationSupportDirectory
            .appendingPathComponent("ShanghaiMetroFare", isDirectory: true)
            .appendingPathComponent("commute_data.json")
    }

    nonisolated static var secureWriteOptions: Data.WritingOptions {
        #if os(iOS)
        [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        #else
        [.atomic]
        #endif
    }

    nonisolated static func readData(from url: URL) throws -> Data {
        let granted = url.startAccessingSecurityScopedResource()
        defer {
            if granted { url.stopAccessingSecurityScopedResource() }
        }
        try Task.checkCancellation()
        var coordinationError: NSError?
        var readResult: Result<Data, Error>?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { readableURL in
            readResult = Result { try readBoundedFile(readableURL) }
        }
        guard coordinationError == nil, let readResult else {
            throw MetroBackupError.unreadable
        }
        return try readResult.get()
    }

    static func decode(_ raw: Data) throws -> (backup: MetroBackup, summary: MetroBackupSummary) {
        let backup: MetroBackup
        do {
            backup = try JSONDecoder().decode(MetroBackup.self, from: raw)
        } catch {
            throw MetroBackupError.invalidFormat
        }
        guard backup.formatVersion >= 1 else {
            throw MetroBackupError.invalidFormat
        }
        guard backup.formatVersion <= currentFormatVersion else {
            throw MetroBackupError.unsupportedVersion
        }
        return (backup, MetroBackupSummary(backup: backup, fileSizeBytes: raw.count))
    }

    static func read(from url: URL) throws -> (backup: MetroBackup, summary: MetroBackupSummary) {
        let raw = try readData(from: url)
        return try decode(raw)
    }

    private nonisolated static func readBoundedFile(_ url: URL) throws -> Data {
        do {
            let values = try url.resolvingSymlinksInPath().resourceValues(forKeys: [.isRegularFileKey])
            guard values.isRegularFile == true else { throw MetroBackupError.unreadable }
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }

            var data = Data()
            while data.count <= maximumBytes {
                try Task.checkCancellation()
                let remaining = maximumBytes + 1 - data.count
                guard let chunk = try handle.read(upToCount: remaining), !chunk.isEmpty else {
                    return data
                }
                data.append(chunk)
            }
            throw MetroBackupError.tooLarge
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as MetroBackupError {
            throw error
        } catch {
            throw MetroBackupError.unreadable
        }
    }
}

struct MetroBackupSummary: Equatable, Sendable {
    let exportedAt: Date
    let purchasedPassText: String
    let rideLogCount: Int
    let commuteRouteText: String
    let monthlyRides: Int
    let busSummaryText: String
    let savedProfileCount: Int
    let recentQueryCount: Int
    let passSnapshotCount: Int
    let checkedSegmentCount: Int
    let archivedPassCount: Int
    let trainCheckInCount: Int
    let fileSizeBytes: Int?

    nonisolated init(backup: MetroBackup, fileSizeBytes: Int? = nil) {
        let d = backup.data
        exportedAt = backup.exportedAt
        if d.purchasedPass.isRegistered {
            let priceText = abs(d.purchasedPass.price.rounded() - d.purchasedPass.price) < 0.001
                ? String(format: "%.0f", d.purchasedPass.price)
                : String(format: "%.1f", d.purchasedPass.price)
            purchasedPassText = "\(d.purchasedPass.totalRides)次卡 · ¥\(priceText)"
        } else {
            purchasedPassText = "未登记已购次卡"
        }
        rideLogCount = d.rideLogs.count
        switch d.passInputMode {
        case .station:
            commuteRouteText = "\(d.passOriginName) ↔ \(d.passDestName)"
        case .manual:
            let formatted = abs(d.manualFare.rounded() - d.manualFare) < 0.001
                ? String(format: "%.0f", d.manualFare)
                : String(format: "%.1f", d.manualFare)
            commuteRouteText = "自定义均价 ¥\(formatted)"
        }
        monthlyRides = d.monthlyRides
        switch d.busMode {
        case .none:
            busSummaryText = "未启用公交接驳"
        case .perTrip:
            busSummaryText = d.busPerTrip >= 2 ? "往返公交换乘（每次 2 段）" : "单程公交换乘（每次 1 段）"
        case .monthly:
            busSummaryText = "按月公交换乘 \(d.busMonthlyCount) 次"
        }
        savedProfileCount = d.savedProfiles.count
        recentQueryCount = d.recentQueries.count
        passSnapshotCount = d.passSnapshots.count
        checkedSegmentCount = d.checkedInSegments.count
        archivedPassCount = d.archivedPasses.count
        trainCheckInCount = d.trainCheckIns.count
        self.fileSizeBytes = fileSizeBytes
    }

    var overviewText: String {
        "乘车 \(rideLogCount) 次 · 线路打卡 \(checkedSegmentCount) 段 · 车辆打卡 \(trainCheckInCount) 列 · 留存卡 \(archivedPassCount) 张"
    }
}

nonisolated enum MetroBackupError: LocalizedError {
    case unreadable
    case tooLarge
    case invalidFormat
    case unsupportedVersion
    case localDataCorrupted

    var errorDescription: String? {
        switch self {
        case .unreadable:
            "无法读取这份备份文件，请重新选择。"
        case .tooLarge:
            "备份文件超过 10 MB，无法导入。"
        case .invalidFormat:
            "这不是有效的申通工具箱备份文件。"
        case .unsupportedVersion:
            "这份备份由更新版本的 App 导出，请先更新应用后再恢复。"
        case .localDataCorrupted:
            "本机存储文件暂时无法读取，请尝试从备份恢复。"
        }
    }
}
