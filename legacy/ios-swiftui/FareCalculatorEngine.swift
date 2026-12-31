import Foundation
import Observation
import SwiftUI

enum MetroPassTier: String, CaseIterable, Identifiable, Codable, Sendable {
    case p35
    case p45
    case p60
    case p90

    var id: String { rawValue }

    var rides: Int {
        switch self {
        case .p35: 35
        case .p45: 45
        case .p60: 60
        case .p90: 90
        }
    }

    var price: Double {
        switch self {
        case .p35: 190
        case .p45: 210
        case .p60: 270
        case .p90: 390
        }
    }

    var name: String { "\(rides)次卡" }
    var shortName: String { "\(rides)次" }
    var fullUnitPrice: Double { price / Double(rides) }

    var tintColor: Color {
        switch self {
        case .p35: .orange
        case .p45: .green
        case .p60: .purple
        case .p90: .pink
        }
    }
}

enum PassInputMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case station = "按起止站"
    case manual = "自定义均价"

    var id: String { rawValue }
}

enum BusTransferMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case none = "无公交"
    case perTrip = "按单次通勤"
    case monthly = "按每月次数"

    var id: String { rawValue }
}

enum OverflowStrategy: String, CaseIterable, Identifiable, Codable, Sendable {
    case regular = "常规补差"
    case rebuy = "续购最优"

    var id: String { rawValue }
}

struct RegularCostBreakdown: Sendable {
    let total: Double
    let metroCost: Double
    let busCost: Double
    let busRaw: Double
    let transferSaved: Double
    let effectiveBusTransfers: Double
    let metroAfterTransfer: Double
}

struct PlanEvaluation: Identifiable, Sendable {
    let id: String
    let tier: MetroPassTier?
    let title: String
    let shortTitle: String
    let subtitle: String
    let tintColor: Color
    let total: Double
    let metroCost: Double
    let busCost: Double
    let transferSaved: Double
    let overflowMetroCost: Double
    let unitCost: Double
    let breakEvenRides: Int?
    let detailNote: String
}

struct CommuteEvaluationSummary: Sendable {
    let plans: [PlanEvaluation]
    let bestPlan: PlanEvaluation
    let regularPlan: PlanEvaluation
    let regularBreakdown: RegularCostBreakdown
    let rawTotal: Double
    let busActive: Bool

    var savingsVsRegular: Double {
        max(0, regularPlan.total - bestPlan.total)
    }

    var annualSavingsVsRegular: Double {
        savingsVsRegular * 12.0
    }
}

struct PriceHikeComparison: Sendable {
    let oldTotal: Double
    let newRegularTotal: Double
    let newBestTotal: Double
    let hedgedAmount: Double
    let hedgePercent: Int
    let netDelta: Double
}

struct PurchasedPassUsageSummary: Sendable {
    let totalRides: Int
    let usedRides: Int
    let remainingRides: Int
    let overflowRides: Int
    let remainingDays: Int
    let validDays: Int
    let passPrice: Double
    let passBusCashCost: Double
    let rawMetroTotal: Double
    let normalMetroTotal: Double
    let normalBusTotal: Double
    let normalTotalWithBus: Double
    let beforeTransferSaved: Double
    let afterTransferSaved: Double
    let monthDiscountSaved: Double
    let effectivePassRecovered: Double
    let perRideNormalMetro: [UUID: Double]

    var totalTransferSaved: Double { beforeTransferSaved + afterTransferSaved }
    var hasBusTransfers: Bool { passBusCashCost > 0.001 }
    var passTotalWithBus: Double { passPrice + passBusCashCost }
    /// 正数表示次卡已回本并省下的金额；负数表示距离回本还差多少元
    var netSavingsVsPass: Double { effectivePassRecovered - passPrice }
    var isBrokenEven: Bool { effectivePassRecovered >= passPrice && passPrice > 0 }
    var breakEvenProgress: Double {
        guard passPrice > 0 else { return 0 }
        return min(1.0, max(0, effectivePassRecovered / passPrice))
    }
    var ridesProgress: Double {
        guard totalRides > 0 else { return 0 }
        return min(1.0, max(0, Double(usedRides) / Double(totalRides)))
    }
}

enum MetroFootprintScope: String, CaseIterable, Identifiable {
    case allTime
    case currentPass

    var id: Self { self }

    var title: String {
        switch self {
        case .allTime: "累计全网"
        case .currentPass: "本期次卡"
        }
    }
}

struct MetroFootprintSummary {
    let checkedSegmentCount: Int
    let totalSegmentCount: Int
    let checkedDistanceKm: Double
    let totalDistanceKm: Double
    let visitedStationIDs: Set<Int>
    let riddenLineIDs: Set<Int>
    let completedLineIDs: Set<Int>

    var segmentProgress: Double {
        guard totalSegmentCount > 0 else { return 0 }
        return min(1.0, Double(checkedSegmentCount) / Double(totalSegmentCount))
    }
}

@Observable
final class CommuteStore {
    let network = MetroNetwork.shared
    let fullMap = MetroFullMapNetwork.shared

    // MARK: - Home Quick Fare Calculator State
    var calcOriginID: Int { didSet { save() } }
    var calcDestID: Int { didSet { save() } }
    var calcFareOffset: Int = 0 { didSet { save() } }

    // MARK: - Pass Planner Registered Commute State
    var passInputMode: PassInputMode = .station { didSet { save() } }
    var passOriginID: Int { didSet { save() } }
    var passDestID: Int { didSet { save() } }
    var passFareOffset: Int = 0 { didSet { save() } }
    var manualFare: Double = 6.0 { didSet { save() } }
    var monthlyRides: Int = 44 { didSet { save() } }
    var overflowStrategy: OverflowStrategy = .regular { didSet { save() } }

    // MARK: - Bus-Metro Transfer Settings (120-min -1 RMB rule)
    var busMode: BusTransferMode = .none { didSet { save() } }
    var busPerTrip: Double = 1.0 { didSet { save() } }
    var busMonthlyCount: Int = 44 { didSet { save() } }
    var busFare: Double = 2.0 { didSet { save() } }

    // MARK: - Purchased Pass & Registered Ride Logs
    var purchasedPass: PurchasedMetroPass = PurchasedMetroPass()
    private(set) var rideLogs: [PassRideRecord] = []

    // MARK: - Manual Metro Line Map Check-Ins, Train Check-Ins & Archived Expired Passes
    private(set) var checkedInSegments: Set<String> = []
    private(set) var currentPassCheckedSegments: Set<String> = []
    private(set) var archivedPasses: [ArchivedMetroPass] = []
    private(set) var trainCheckIns: [TrainCheckInRecord] = []

    // MARK: - UI Theme, Appearance & Color Preferences
    var preferences: AppPreferences = AppPreferences() { didSet { save() } }

    func updatePreferences(_ mutate: (inout AppPreferences) -> Void) {
        var updated = preferences
        mutate(&updated)
        preferences = updated
    }

    // MARK: - Local Stored Collections
    private(set) var savedProfiles: [SavedCommuteProfile] = []
    private(set) var recentQueries: [RecentFareQuery] = []
    private(set) var passSnapshots: [MonthlyPassSnapshot] = []
    private(set) var lastSavedAt: Date? = nil
    private(set) var localStorageFileSizeBytes: Int? = nil
    private(set) var loadError: String? = nil

    // MARK: - Persistence
    private let legacyDefaultsKey = "shmetro_ios_commute_store_v1"
    private let storageFileURL: URL
    private let excludeFromBackup: Bool
    private var isLoading = false

    private struct LegacyDefaultsSnapshot: Codable {
        var calcOriginName: String
        var calcDestName: String
        var calcFareOffset: Int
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
    }

    init(file: URL? = nil) {
        self.storageFileURL = file ?? MetroBackup.localStorageURL
        self.excludeFromBackup = file == nil
        let defaultOrigin = network.stationID(named: "人民广场") ?? 0
        let defaultDest = network.stationID(named: "张江高科") ?? min(1, max(0, network.stations.count - 1))
        self.calcOriginID = defaultOrigin
        self.calcDestID = defaultDest
        self.passOriginID = defaultOrigin
        self.passDestID = defaultDest
        reloadFromDisk()
    }

    // MARK: - Derived Route & Fare Properties

    var calcRoute: MetroRouteResult? {
        network.shortestRoute(from: calcOriginID, to: calcDestID)
    }

    var calcEffectiveFare: Int {
        max(3, (calcRoute?.fare2026 ?? 6) + calcFareOffset)
    }

    var passRoute: MetroRouteResult? {
        network.shortestRoute(from: passOriginID, to: passDestID)
    }

    var passEffectiveFare: Double {
        switch passInputMode {
        case .station:
            return Double(max(3, (passRoute?.fare2026 ?? 6) + passFareOffset))
        case .manual:
            return max(3.0, min(20.0, manualFare))
        }
    }

    var isBusActive: Bool {
        switch busMode {
        case .none: false
        case .perTrip: busPerTrip > 0
        case .monthly: busMonthlyCount > 0
        }
    }

    var passRouteTitle: String {
        switch passInputMode {
        case .station:
            let a = network.station(for: passOriginID)?.name ?? "出发站"
            let b = network.station(for: passDestID)?.name ?? "目的站"
            return "\(a) ↔ \(b)"
        case .manual:
            return "自定义均价 ¥\(Self.formatYuan(passEffectiveFare))/次"
        }
    }

    var busModeSummary: String {
        guard isBusActive else { return "无公交接驳" }
        switch busMode {
        case .none:
            return "无公交接驳"
        case .perTrip:
            if busPerTrip == 0.5 { return "单程接驳 0.5次/趟 · ¥\(Int(busFare))公交" }
            if busPerTrip == 1.0 { return "单端往返 1次/趟 · ¥\(Int(busFare))公交" }
            if busPerTrip == 2.0 { return "两端接驳 2次/趟 · ¥\(Int(busFare))公交" }
            return "每趟 \(Self.formatYuan(busPerTrip)) 次 · ¥\(Int(busFare))公交"
        case .monthly:
            return "每月 \(busMonthlyCount) 次换乘 · ¥\(Int(busFare))公交"
        }
    }

    // MARK: - Actions

    func swapCalcStations() {
        let tmp = calcOriginID
        calcOriginID = calcDestID
        calcDestID = tmp
    }

    func swapPassStations() {
        let tmp = passOriginID
        passOriginID = passDestID
        passDestID = tmp
    }

    func applyCalcRouteToPassPlanner() {
        passInputMode = .station
        passOriginID = calcOriginID
        passDestID = calcDestID
        passFareOffset = calcFareOffset
    }

    // MARK: - Exact Official 2026.12.01 Billing Formulas

    func effectiveBusTransfers(for rides: Int) -> Double {
        guard rides > 0 else { return 0 }
        switch busMode {
        case .none:
            return 0
        case .perTrip:
            return min(Double(2 * rides), max(0, busPerTrip * Double(rides)))
        case .monthly:
            return min(Double(2 * rides), max(0, Double(busMonthlyCount)))
        }
    }

    func regularBreakdown(rides: Int, fare: Double, busTransfers: Double? = nil) -> RegularCostBreakdown {
        guard rides > 0 else {
            return RegularCostBreakdown(
                total: 0, metroCost: 0, busCost: 0, busRaw: 0,
                transferSaved: 0, effectiveBusTransfers: 0, metroAfterTransfer: 0
            )
        }
        let effBus = min(Double(2 * rides), max(0, busTransfers ?? effectiveBusTransfers(for: rides)))
        let mBefore = effBus / 2.0 // 公交→地铁: Metro -1 RMB BEFORE 90-yuan threshold
        let mAfter = effBus / 2.0  // 地铁→公交: Bus -1 RMB directly

        let metroRaw = Double(rides) * fare
        let metroAfterTransfer = max(0, metroRaw - mBefore * min(1.0, fare))
        let metroCost = metroAfterTransfer <= 90.0
            ? metroAfterTransfer
            : 90.0 + (metroAfterTransfer - 90.0) * 0.9

        let busRaw = effBus * busFare
        let busCost = max(0, busRaw - mAfter * min(1.0, busFare))

        let noTransferMetro = metroRaw <= 90.0 ? metroRaw : 90.0 + (metroRaw - 90.0) * 0.9
        let transferSaved = max(0, (noTransferMetro + busRaw) - (metroCost + busCost))

        return RegularCostBreakdown(
            total: metroCost + busCost,
            metroCost: metroCost,
            busCost: busCost,
            busRaw: busRaw,
            transferSaved: transferSaved,
            effectiveBusTransfers: effBus,
            metroAfterTransfer: metroAfterTransfer
        )
    }

    func passCostBreakdown(tier: MetroPassTier, rides: Int, fare: Double, strategy: OverflowStrategy? = nil) -> (total: Double, metroCost: Double, busCost: Double, overflowMetroCost: Double) {
        let strat = strategy ?? overflowStrategy
        let mBus = effectiveBusTransfers(for: rides)
        guard rides > 0 else { return (tier.price, tier.price, 0, 0) }

        if rides <= tier.rides {
            let busCost = mBus * busFare
            return (tier.price + busCost, tier.price, busCost, 0)
        }

        let excess = rides - tier.rides
        let mBusCovered = mBus * (Double(tier.rides) / Double(rides))
        let mBusExcess = mBus - mBusCovered
        let coveredBusCost = mBusCovered * busFare

        if strat == .rebuy {
            let busPerRide = mBus / Double(rides)
            let rem = optimalRemainderDP(excess: excess, fare: fare, busPerRide: busPerRide)
            return (
                tier.price + coveredBusCost + rem.total,
                tier.price + rem.metroCost,
                coveredBusCost + rem.busCost,
                rem.metroCost
            )
        }

        let ov = regularBreakdown(rides: excess, fare: fare, busTransfers: mBusExcess)
        return (
            tier.price + coveredBusCost + ov.total,
            tier.price + ov.metroCost,
            coveredBusCost + ov.busCost,
            ov.metroCost
        )
    }

    private func optimalRemainderDP(excess: Int, fare: Double, busPerRide: Double) -> (total: Double, metroCost: Double, busCost: Double) {
        guard excess > 0 else { return (0, 0, 0) }
        var dp: [(total: Double, metroCost: Double, busCost: Double)] = Array(repeating: (0, 0, 0), count: excess + 1)
        for i in 1...excess {
            let reg = regularBreakdown(rides: i, fare: fare, busTransfers: Double(i) * busPerRide)
            var best = (total: reg.total, metroCost: reg.metroCost, busCost: reg.busCost)
            for tier in MetroPassTier.allCases {
                let covered = min(i, tier.rides)
                let prev = i <= tier.rides ? dp[0] : dp[i - tier.rides]
                let covBus = Double(covered) * busPerRide * busFare
                let tot = tier.price + covBus + prev.total
                if tot < best.total - 1e-6 {
                    best = (tot, tier.price + prev.metroCost, covBus + prev.busCost)
                }
            }
            dp[i] = best
        }
        return dp[excess]
    }

    /// Exact single-pass break-even threshold within 1...tier.rides
    func breakEvenRides(for tier: MetroPassTier, fare: Double) -> Int? {
        for n in 1...tier.rides {
            let passTot = passCostBreakdown(tier: tier, rides: n, fare: fare, strategy: .regular).total
            let regTot = regularBreakdown(rides: n, fare: fare).total
            if passTot < regTot - 1e-6 {
                return n
            }
        }
        return nil
    }

    func evaluate(rides: Int? = nil, fare: Double? = nil) -> CommuteEvaluationSummary {
        let n = max(1, rides ?? monthlyRides)
        let f = fare ?? passEffectiveFare
        let busOn = isBusActive
        let reg = regularBreakdown(rides: n, fare: f)
        let rawTotal = Double(n) * f + reg.busRaw

        let avgPre = reg.metroAfterTransfer / Double(n)
        let discThresholdN = avgPre > 0 ? Int(ceil(90.0 / avgPre)) : 999
        let regNote: String = if busOn {
            "地铁 ¥\(String(format: "%.1f", reg.metroCost)) + 公交 ¥\(String(format: "%.1f", reg.busCost))（换乘省 ¥\(String(format: "%.1f", reg.transferSaved))）"
        } else if reg.metroAfterTransfer > 90.0 {
            "已触发满 90 元 9 折（约第 \(discThresholdN) 次起）"
        } else {
            "未满 90 元，距 9 折还差 ¥\(String(format: "%.1f", 90.0 - reg.metroAfterTransfer))"
        }

        let regEval = PlanEvaluation(
            id: "regular",
            tier: nil,
            title: busOn ? "不买次卡（9折+换乘）" : "不买次卡（满90元9折）",
            shortTitle: busOn ? "常规联乘" : "常规9折",
            subtitle: busOn ? "交通卡/随申码 · 享换乘-1元" : "按次扣费 · 满90元后9折",
            tintColor: .blue,
            total: reg.total,
            metroCost: reg.metroCost,
            busCost: reg.busCost,
            transferSaved: reg.transferSaved,
            overflowMetroCost: 0,
            unitCost: reg.total / Double(n),
            breakEvenRides: nil,
            detailNote: regNote
        )

        let passEvals: [PlanEvaluation] = MetroPassTier.allCases.map { tier in
            let bd = passCostBreakdown(tier: tier, rides: n, fare: f)
            let be = breakEvenRides(for: tier, fare: f)
            let busSuffix = busOn ? " · 公交全价 ¥\(String(format: "%.0f", bd.busCost))" : ""
            let note: String = if n < tier.rides {
                "余 \(tier.rides - n) 次未用\(busSuffix)"
            } else if n == tier.rides {
                "恰好用满套餐最低单价\(busSuffix)"
            } else {
                "超出 \(n - tier.rides) 次，地铁补差 ¥\(String(format: "%.1f", bd.overflowMetroCost))\(busSuffix)"
            }
            return PlanEvaluation(
                id: tier.rawValue,
                tier: tier,
                title: "\(tier.name)（¥\(Int(tier.price))）",
                shortTitle: tier.name,
                subtitle: "满用 ¥\(String(format: "%.2f", tier.fullUnitPrice))/次 · 30自然日有效",
                tintColor: tier.tintColor,
                total: bd.total,
                metroCost: bd.metroCost,
                busCost: bd.busCost,
                transferSaved: 0,
                overflowMetroCost: bd.overflowMetroCost,
                unitCost: bd.total / Double(n),
                breakEvenRides: be,
                detailNote: note
            )
        }

        let all = [regEval] + passEvals
        let best = all.min(by: { $0.total < $1.total - 1e-6 }) ?? regEval
        return CommuteEvaluationSummary(
            plans: all,
            bestPlan: best,
            regularPlan: regEval,
            regularBreakdown: reg,
            rawTotal: rawTotal,
            busActive: busOn
        )
    }

    func priceHikeComparison() -> PriceHikeComparison? {
        guard passInputMode == .station, let route = passRoute else { return nil }
        let n = max(1, monthlyRides)
        let effBus = effectiveBusTransfers(for: n)
        let mBefore = effBus / 2.0
        let mAfter = effBus / 2.0
        let oldFare = Double(route.fareOld)
        let oldMetroPre = max(0, Double(n) * oldFare - mBefore * min(1.0, oldFare))
        let oldMetro = oldMetroPre <= 70.0 ? oldMetroPre : 70.0 + (oldMetroPre - 70.0) * 0.9
        let oldBus = max(0, effBus * busFare - mAfter * min(1.0, busFare))
        let oldTotal = oldMetro + oldBus

        let eval = evaluate()
        let rawHike = eval.regularPlan.total - oldTotal
        let netDelta = eval.bestPlan.total - oldTotal
        let hedged = max(0, rawHike - netDelta)
        let pct = rawHike > 0.1 ? min(100, Int(round((hedged / rawHike) * 100.0))) : 0

        return PriceHikeComparison(
            oldTotal: oldTotal,
            newRegularTotal: eval.regularPlan.total,
            newBestTotal: eval.bestPlan.total,
            hedgedAmount: hedged,
            hedgePercent: pct,
            netDelta: netDelta
        )
    }

    static func formatYuan(_ value: Double) -> String {
        if abs(value.rounded() - value) < 0.001 {
            return String(format: "%.0f", value)
        }
        return String(format: "%.1f", value)
    }

    // MARK: - Saved Profiles, Recent Queries & Monthly Snapshots

    @discardableResult
    func saveCurrentProfile(named rawName: String) -> SavedCommuteProfile {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = trimmed.isEmpty ? passRouteTitle : trimmed
        let profile = SavedCommuteProfile(
            name: resolvedName,
            passInputMode: passInputMode,
            passOriginName: network.station(for: passOriginID)?.name ?? "人民广场",
            passDestName: network.station(for: passDestID)?.name ?? "张江高科",
            passFareOffset: passFareOffset,
            manualFare: manualFare,
            monthlyRides: monthlyRides,
            overflowStrategy: overflowStrategy,
            busMode: busMode,
            busPerTrip: busPerTrip,
            busMonthlyCount: busMonthlyCount,
            busFare: busFare,
            updatedAt: .now
        )
        savedProfiles.removeAll { $0.name == resolvedName }
        savedProfiles.insert(profile, at: 0)
        if savedProfiles.count > 24 {
            savedProfiles = Array(savedProfiles.prefix(24))
        }
        save()
        return profile
    }

    func applyProfile(_ profile: SavedCommuteProfile) {
        isLoading = true
        passInputMode = profile.passInputMode
        if let originID = network.stationID(named: profile.passOriginName) {
            passOriginID = originID
        }
        if let destID = network.stationID(named: profile.passDestName) {
            passDestID = destID
        }
        passFareOffset = max(-5, min(5, profile.passFareOffset))
        manualFare = max(3, min(20, profile.manualFare))
        monthlyRides = max(1, min(150, profile.monthlyRides))
        overflowStrategy = profile.overflowStrategy
        busMode = profile.busMode
        busPerTrip = profile.busPerTrip
        busMonthlyCount = max(0, min(200, profile.busMonthlyCount))
        busFare = max(1, min(4, profile.busFare))
        isLoading = false
        save()
    }

    func deleteProfile(id: SavedCommuteProfile.ID) {
        savedProfiles.removeAll { $0.id == id }
        save()
    }

    func recordRecentQuery(originID: Int, destID: Int, fareOffset: Int = 0) {
        guard originID != destID,
              let originName = network.station(for: originID)?.name,
              let destName = network.station(for: destID)?.name else { return }
        let entry = RecentFareQuery(
            originName: originName,
            destName: destName,
            fareOffset: fareOffset,
            queriedAt: .now
        )
        recentQueries.removeAll { $0.routeKey == entry.routeKey }
        recentQueries.insert(entry, at: 0)
        if recentQueries.count > 20 {
            recentQueries = Array(recentQueries.prefix(20))
        }
        save()
    }

    func applyRecentQuery(_ query: RecentFareQuery) {
        guard let originID = network.stationID(named: query.originName),
              let destID = network.stationID(named: query.destName) else { return }
        isLoading = true
        calcOriginID = originID
        calcDestID = destID
        calcFareOffset = max(-5, min(5, query.fareOffset))
        isLoading = false
        recordRecentQuery(originID: originID, destID: destID, fareOffset: calcFareOffset)
    }

    func clearRecentQueries() {
        recentQueries.removeAll()
        save()
    }

    @discardableResult
    func recordCurrentPassSnapshot(note: String = "") -> MonthlyPassSnapshot {
        let eval = evaluate()
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let defaultTitle = Date.now.formatted(
            .dateTime.year().month().locale(Locale(identifier: "zh_CN"))
        ) + " 通勤测算"
        let snapshot = MonthlyPassSnapshot(
            title: trimmed.isEmpty ? defaultTitle : trimmed,
            routeSummary: passRouteTitle,
            baseFare: passEffectiveFare,
            monthlyRides: monthlyRides,
            busSummary: busModeSummary,
            bestPlanTitle: eval.bestPlan.shortTitle,
            bestCost: eval.bestPlan.total,
            regularCost: eval.regularPlan.total,
            savings: eval.savingsVsRegular,
            createdAt: .now
        )
        passSnapshots.insert(snapshot, at: 0)
        if passSnapshots.count > 36 {
            passSnapshots = Array(passSnapshots.prefix(36))
        }
        save()
        return snapshot
    }

    func deletePassSnapshot(id: MonthlyPassSnapshot.ID) {
        passSnapshots.removeAll { $0.id == id }
        save()
    }

    func clearPassSnapshots() {
        passSnapshots.removeAll()
        save()
    }

    // MARK: - Purchased Pass Registration & Ride Logging

    func updatePurchasedPass(
        totalRides: Int,
        price: Double,
        activationDate: Date,
        validDays: Int = 30,
        resetRideLogs: Bool = false,
        archivePreviousFirst: Bool = false
    ) {
        if archivePreviousFirst, purchasedPass.isRegistered {
            _ = archiveCurrentPass(resetForNewPass: false)
        }
        purchasedPass = PurchasedMetroPass(
            isRegistered: true,
            totalRides: max(1, min(300, totalRides)),
            price: max(0, price),
            activationDate: activationDate,
            validDays: max(1, min(365, validDays))
        )
        if resetRideLogs {
            rideLogs.removeAll()
            currentPassCheckedSegments.removeAll()
        }
        save()
    }

    func resetPurchasedPass() {
        purchasedPass = PurchasedMetroPass()
        rideLogs.removeAll()
        currentPassCheckedSegments.removeAll()
        save()
    }

    func addRideRecord(
        originID: Int,
        destID: Int,
        singleFare: Int,
        hasBusBefore: Bool,
        hasBusAfter: Bool,
        busFare: Double,
        date: Date = .now,
        roundTrip: Bool = false,
        actualLineNames: [String] = [],
        viaStationNames: [String] = []
    ) {
        let originName = network.station(for: originID)?.name ?? "出发站"
        let destName = network.station(for: destID)?.name ?? "目的站"
        let cleanFare = max(3, singleFare)
        let cleanBus = max(1.0, min(10.0, busFare))

        // If user did not explicitly specify lines, only prefill when origin & dest share a direct single line
        var resolvedLines = fullMap.orderLinesForTrip(
            actualLineNames,
            originName: originName,
            destName: destName,
            viaStationNames: viaStationNames
        )
        if resolvedLines.isEmpty,
           let oSt = network.station(for: originID),
           let dSt = network.station(for: destID) {
            let common = Set(oSt.lineIDs).intersection(Set(dSt.lineIDs))
            if common.count == 1, let lid = common.first, let name = network.line(for: lid)?.name {
                resolvedLines = [name]
            }
        }

        if !purchasedPass.isRegistered {
            purchasedPass.isRegistered = true
        }

        let outbound = PassRideRecord(
            date: date,
            originName: originName,
            destName: destName,
            singleFare: cleanFare,
            hasBusBefore: hasBusBefore,
            hasBusAfter: hasBusAfter,
            busFare: cleanBus,
            actualLineNames: resolvedLines,
            viaStationNames: viaStationNames
        )
        rideLogs.insert(outbound, at: 0)
        syncRideToFullMap(outbound)

        if roundTrip {
            // 返程时，去程的「进站前公交」对应返程的「出站后公交」，反之亦然
            let reversedVia = Array(viaStationNames.reversed())
            let inboundLines = fullMap.orderLinesForTrip(
                Array(resolvedLines.reversed()),
                originName: destName,
                destName: originName,
                viaStationNames: reversedVia
            )
            let inbound = PassRideRecord(
                date: date.addingTimeInterval(60),
                originName: destName,
                destName: originName,
                singleFare: cleanFare,
                hasBusBefore: hasBusAfter,
                hasBusAfter: hasBusBefore,
                busFare: cleanBus,
                actualLineNames: inboundLines,
                viaStationNames: reversedVia
            )
            rideLogs.insert(inbound, at: 0)
            syncRideToFullMap(inbound)
        }

        rideLogs.sort { $0.date > $1.date }
        save()
    }

    /// 首页一键复用最近一笔通勤记录（支持原方向「同路线 +1」或反方向「记返程 +1」）。
    @discardableResult
    func quickRepeatRide(_ source: PassRideRecord, reverse: Bool) -> PassRideRecord {
        if !purchasedPass.isRegistered {
            purchasedPass.isRegistered = true
        }
        let nextOrigin = reverse ? source.destName : source.originName
        let nextDest = reverse ? source.originName : source.destName
        let nextVia = reverse ? Array(source.viaStationNames.reversed()) : source.viaStationNames
        let nextLines = fullMap.orderLinesForTrip(
            reverse ? Array(source.actualLineNames.reversed()) : source.actualLineNames,
            originName: nextOrigin,
            destName: nextDest,
            viaStationNames: nextVia
        )
        let next = PassRideRecord(
            date: .now,
            originName: nextOrigin,
            destName: nextDest,
            singleFare: max(3, source.singleFare),
            hasBusBefore: reverse ? source.hasBusAfter : source.hasBusBefore,
            hasBusAfter: reverse ? source.hasBusBefore : source.hasBusAfter,
            busFare: max(1.0, min(10.0, source.busFare)),
            actualLineNames: nextLines,
            viaStationNames: nextVia
        )
        rideLogs.insert(next, at: 0)
        syncRideToFullMap(next)
        rideLogs.sort { $0.date > $1.date }
        save()
        return next
    }

    func updateRideRecord(_ updated: PassRideRecord) {
        guard let idx = rideLogs.firstIndex(where: { $0.id == updated.id }) else { return }
        let previous = rideLogs[idx]
        var clean = updated
        clean.singleFare = max(3, min(30, updated.singleFare))
        clean.busFare = max(1.0, min(10.0, updated.busFare))
        clean.actualLineNames = fullMap.orderLinesForTrip(
            updated.actualLineNames,
            originName: updated.originName,
            destName: updated.destName,
            viaStationNames: updated.viaStationNames
        )
        rideLogs[idx] = clean

        let oldKeys = Set(fullMap.segmentsForRide(
            originName: previous.originName,
            destName: previous.destName,
            actualLineNames: previous.actualLineNames,
            viaStationNames: previous.viaStationNames
        ).map(\.key))
        let newKeys = Set(fullMap.segmentsForRide(
            originName: clean.originName,
            destName: clean.destName,
            actualLineNames: clean.actualLineNames,
            viaStationNames: clean.viaStationNames
        ).map(\.key))

        let removedCandidates = oldKeys.subtracting(newKeys)
        if !removedCandidates.isEmpty {
            var stillCovered: Set<String> = []
            for other in rideLogs where other.id != clean.id {
                let keys = fullMap.segmentsForRide(
                    originName: other.originName,
                    destName: other.destName,
                    actualLineNames: other.actualLineNames,
                    viaStationNames: other.viaStationNames
                ).map(\.key)
                stillCovered.formUnion(keys)
            }
            for archived in archivedPasses {
                for other in archived.rideLogs {
                    let keys = fullMap.segmentsForRide(
                        originName: other.originName,
                        destName: other.destName,
                        actualLineNames: other.actualLineNames,
                        viaStationNames: other.viaStationNames
                    ).map(\.key)
                    stillCovered.formUnion(keys)
                }
            }
            checkedInSegments.subtract(removedCandidates.subtracting(stillCovered))
        }
        checkedInSegments.formUnion(newKeys)

        rideLogs.sort { $0.date > $1.date }
        save()
    }

    func deleteRideRecord(id: PassRideRecord.ID) {
        rideLogs.removeAll { $0.id == id }
        save()
    }

    func clearRideLogs() {
        rideLogs.removeAll()
        save()
    }

    /// 严格按 2026.12.01 官方规则核算已登记行程的「正常刷卡价」与「次卡回本进度」：
    /// - 进站前公交→地铁（120 分钟）：地铁票先减 1 元再计入当月满 90 元 9 折累计池；
    /// - 出站后地铁→公交（120 分钟）：后段公交减 1 元（次卡不享该减免）；
    /// - 自然月累计满 90 元，超出部分自动 9 折（跨自然月自动分月重置累计池）。
    func purchasedPassSummary(asOf now: Date = .now) -> PurchasedPassUsageSummary {
        let cal = Calendar.current
        let chronological = rideLogs.sorted { $0.date < $1.date }

        var monthlyMetroPool: [Int: Double] = [:]
        var rawMetroTotal = 0.0
        var normalMetroTotal = 0.0
        var normalBusTotal = 0.0
        var passBusCashCost = 0.0
        var beforeTransferSaved = 0.0
        var afterTransferSaved = 0.0
        var monthDiscountSaved = 0.0
        var perRideNormalMetro: [UUID: Double] = [:]

        for ride in chronological {
            let rawMetro = Double(max(3, ride.singleFare))
            rawMetroTotal += rawMetro

            let beforeSaved = ride.hasBusBefore ? min(1.0, rawMetro) : 0.0
            beforeTransferSaved += beforeSaved
            let metroIntoPool = max(0.0, rawMetro - beforeSaved)

            let comps = cal.dateComponents([.year, .month], from: ride.date)
            let monthKey = (comps.year ?? 2026) * 100 + (comps.month ?? 1)
            let prevPool = monthlyMetroPool[monthKey, default: 0.0]
            let newPool = prevPool + metroIntoPool
            monthlyMetroPool[monthKey] = newPool

            let paidMetro: Double
            if newPool <= 90.0 {
                paidMetro = metroIntoPool
            } else if prevPool >= 90.0 {
                paidMetro = metroIntoPool * 0.9
            } else {
                paidMetro = (90.0 - prevPool) + (newPool - 90.0) * 0.9
            }
            monthDiscountSaved += max(0.0, metroIntoPool - paidMetro)
            normalMetroTotal += paidMetro
            perRideNormalMetro[ride.id] = paidMetro

            let afterSaved = ride.hasBusAfter ? min(1.0, ride.busFare) : 0.0
            afterTransferSaved += afterSaved
            let normalBus = (ride.hasBusBefore ? ride.busFare : 0.0)
                + (ride.hasBusAfter ? max(0.0, ride.busFare - afterSaved) : 0.0)
            let passBus = Double(ride.busSegmentCount) * ride.busFare
            normalBusTotal += normalBus
            passBusCashCost += passBus
        }

        let normalTotalWithBus = normalMetroTotal + normalBusTotal
        let effectiveRecovered = max(0.0, normalTotalWithBus - passBusCashCost)
        let used = rideLogs.count
        let total = max(1, purchasedPass.totalRides)

        return PurchasedPassUsageSummary(
            totalRides: total,
            usedRides: used,
            remainingRides: max(0, total - used),
            overflowRides: max(0, used - total),
            remainingDays: purchasedPass.remainingDays(asOf: now),
            validDays: purchasedPass.validDays,
            passPrice: purchasedPass.price,
            passBusCashCost: passBusCashCost,
            rawMetroTotal: rawMetroTotal,
            normalMetroTotal: normalMetroTotal,
            normalBusTotal: normalBusTotal,
            normalTotalWithBus: normalTotalWithBus,
            beforeTransferSaved: beforeTransferSaved,
            afterTransferSaved: afterTransferSaved,
            monthDiscountSaved: monthDiscountSaved,
            effectivePassRecovered: effectiveRecovered,
            perRideNormalMetro: perRideNormalMetro
        )
    }

    // MARK: - Full 24-Line Metro Map Check-Ins (Independent of Pass by Default, Local Only)

    func checkedSegments(for scope: MetroFootprintScope) -> Set<String> {
        switch scope {
        case .allTime: checkedInSegments
        case .currentPass: currentPassCheckedSegments
        }
    }

    func toggleSegmentCheckIn(_ key: String, scope: MetroFootprintScope = .allTime, syncWithCurrentPass: Bool = false) {
        guard fullMap.segmentByKey[key] != nil else { return }
        switch scope {
        case .allTime:
            if checkedInSegments.contains(key) {
                checkedInSegments.remove(key)
                if syncWithCurrentPass {
                    currentPassCheckedSegments.remove(key)
                }
            } else {
                checkedInSegments.insert(key)
                if syncWithCurrentPass && purchasedPass.isRegistered {
                    currentPassCheckedSegments.insert(key)
                }
            }
        case .currentPass:
            if currentPassCheckedSegments.contains(key) {
                currentPassCheckedSegments.remove(key)
            } else {
                currentPassCheckedSegments.insert(key)
                checkedInSegments.insert(key)
            }
        }
        save()
    }

    @discardableResult
    func toggleLineRangeCheckIn(
        lineID: Int,
        from startID: Int,
        to endID: Int,
        scope: MetroFootprintScope = .allTime,
        syncWithCurrentPass: Bool = false
    ) -> (marked: Bool, count: Int) {
        let segs = fullMap.linePathSegments(lineID: lineID, from: startID, to: endID)
        guard !segs.isEmpty else { return (false, 0) }
        let keys = segs.map(\.key)
        let activeSet = checkedSegments(for: scope)
        let allChecked = keys.allSatisfy { activeSet.contains($0) }
        let shouldCheck = !allChecked
        setSegmentsCheckIn(keys, checked: shouldCheck, scope: scope, syncWithCurrentPass: syncWithCurrentPass)
        return (shouldCheck, keys.count)
    }

    func setSegmentsCheckIn(
        _ keys: [String],
        checked: Bool,
        scope: MetroFootprintScope = .allTime,
        syncWithCurrentPass: Bool = false
    ) {
        let validKeys = keys.filter { fullMap.segmentByKey[$0] != nil }
        guard !validKeys.isEmpty else { return }
        switch scope {
        case .allTime:
            if checked {
                checkedInSegments.formUnion(validKeys)
                if syncWithCurrentPass && purchasedPass.isRegistered {
                    currentPassCheckedSegments.formUnion(validKeys)
                }
            } else {
                checkedInSegments.subtract(validKeys)
                if syncWithCurrentPass {
                    currentPassCheckedSegments.subtract(validKeys)
                }
            }
        case .currentPass:
            if checked {
                currentPassCheckedSegments.formUnion(validKeys)
                checkedInSegments.formUnion(validKeys)
            } else {
                currentPassCheckedSegments.subtract(validKeys)
            }
        }
        save()
    }

    func setEntireLineCheckIn(
        lineID: Int,
        checked: Bool,
        scope: MetroFootprintScope = .allTime,
        syncWithCurrentPass: Bool = false
    ) {
        let keys = fullMap.segments(for: lineID).map(\.key)
        setSegmentsCheckIn(keys, checked: checked, scope: scope, syncWithCurrentPass: syncWithCurrentPass)
    }

    func clearCheckIns(scope: MetroFootprintScope) {
        switch scope {
        case .allTime:
            checkedInSegments.removeAll()
        case .currentPass:
            currentPassCheckedSegments.removeAll()
        }
        save()
    }

    /// 将单条次卡乘车记录自动同步点亮至全路网打卡。
    @discardableResult
    private func syncRideToFullMap(_ ride: PassRideRecord) -> Int {
        let keys = fullMap.segmentsForRide(
            originName: ride.originName,
            destName: ride.destName,
            actualLineNames: ride.actualLineNames,
            viaStationNames: ride.viaStationNames
        ).map(\.key)
        let before = checkedInSegments.count
        checkedInSegments.formUnion(keys)
        return checkedInSegments.count - before
    }

    /// 将当前及历史留存的所有次卡乘车记录批量同步至全路网打卡（返回新点亮的路段数）。
    @discardableResult
    func syncAllPassRidesToFullMap() -> Int {
        let before = checkedInSegments.count
        for ride in rideLogs {
            _ = syncRideToFullMap(ride)
        }
        for pass in archivedPasses {
            for ride in pass.rideLogs {
                _ = syncRideToFullMap(ride)
            }
        }
        let added = checkedInSegments.count - before
        if added > 0 {
            save()
        }
        return added
    }

    func footprintSummary(for scope: MetroFootprintScope = .allTime) -> MetroFootprintSummary {
        let active = checkedSegments(for: scope)
        var distanceKm = 0.0
        var stationIDs: Set<Int> = []
        var lineCounts: [Int: Int] = [:]

        for key in active {
            guard let seg = fullMap.segmentByKey[key] else { continue }
            distanceKm += seg.distanceKm
            stationIDs.insert(seg.fromID)
            stationIDs.insert(seg.toID)
            lineCounts[seg.lineID, default: 0] += 1
        }

        var completedLines: Set<Int> = []
        for line in fullMap.lines {
            let total = fullMap.segments(for: line.id).count
            if total > 0 && lineCounts[line.id, default: 0] >= total {
                completedLines.insert(line.id)
            }
        }

        return MetroFootprintSummary(
            checkedSegmentCount: active.count,
            totalSegmentCount: fullMap.allSegments.count,
            checkedDistanceKm: distanceKm,
            totalDistanceKm: fullMap.totalNetworkDistanceKm,
            visitedStationIDs: stationIDs,
            riddenLineIDs: Set(lineCounts.keys),
            completedLineIDs: completedLines
        )
    }

    // MARK: - Rolling Stock / Train Number Manual Check-Ins (Local Only)

    func trainCheckIn(for trainNumber: String) -> TrainCheckInRecord? {
        let normalized = trainNumber.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return trainCheckIns.first { $0.trainNumber.uppercased() == normalized }
    }

    @discardableResult
    func checkInTrain(
        number: String,
        modelCode: String,
        lineName: String
    ) -> TrainCheckInRecord {
        let cleanNum = number.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if let existing = trainCheckIns.first(where: { $0.trainNumber.uppercased() == cleanNum }) {
            return existing
        }
        let rec = TrainCheckInRecord(
            trainNumber: cleanNum,
            modelCode: modelCode,
            lineName: lineName,
            rideCount: 1,
            firstRiddenAt: .now,
            lastRiddenAt: .now,
            note: ""
        )
        trainCheckIns.append(rec)
        sortTrainCheckIns()
        save()
        return rec
    }

    func removeTrainCheckIn(trainNumber: String) {
        let cleanNum = trainNumber.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        trainCheckIns.removeAll { $0.trainNumber.uppercased() == cleanNum }
        save()
    }

    private func sortTrainCheckIns() {
        let order = MetroFleetDatabase.shared.lineNamesOrdered
        trainCheckIns.sort { lhs, rhs in
            let li = order.firstIndex(of: lhs.lineName) ?? 999
            let ri = order.firstIndex(of: rhs.lineName) ?? 999
            if li != ri { return li < ri }
            if lhs.lineName != rhs.lineName { return lhs.lineName < rhs.lineName }
            return lhs.trainNumber.localizedStandardCompare(rhs.trainNumber) == .orderedAscending
        }
    }

    // MARK: - Expired / Completed Pass Keepsake Archival (Derived Strictly From Logged Rides)

    func footprint(from rides: [PassRideRecord]) -> (stationNames: [String], lineNames: [String]) {
        var stationIDSet: Set<Int> = []
        var fallbackStationNames: [String] = []
        var lineIDSet: Set<Int> = []
        var fallbackLineNames: [String] = []

        func addStationName(_ name: String) {
            let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { return }
            if let sid = fullMap.stationID(named: clean) {
                stationIDSet.insert(sid)
            } else if !fallbackStationNames.contains(clean) {
                fallbackStationNames.append(clean)
            }
        }

        func addLineName(_ name: String) {
            let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { return }
            if let lid = fullMap.lineID(named: clean) {
                lineIDSet.insert(lid)
            } else if !fallbackLineNames.contains(clean) {
                fallbackLineNames.append(clean)
            }
        }

        for ride in rides {
            addStationName(ride.originName)
            addStationName(ride.destName)
            for via in ride.viaStationNames {
                addStationName(via)
            }

            if !ride.actualLineNames.isEmpty {
                for lineName in ride.actualLineNames {
                    addLineName(lineName)
                }
            } else if let oID = fullMap.stationID(named: ride.originName),
                      let dID = fullMap.stationID(named: ride.destName),
                      let oSt = fullMap.station(for: oID),
                      let dSt = fullMap.station(for: dID) {
                // Only infer a line if origin & dest share a single direct line
                let common = Set(oSt.lineIDs).intersection(Set(dSt.lineIDs))
                if common.count == 1, let directLine = common.first {
                    lineIDSet.insert(directLine)
                }
            }
        }

        let orderedLines = fullMap.lines
            .filter { lineIDSet.contains($0.id) }
            .map(\.name) + fallbackLineNames

        let orderedStations = stationIDSet
            .sorted()
            .compactMap { fullMap.station(for: $0)?.name } + fallbackStationNames

        return (orderedStations, orderedLines)
    }

    func currentPassFootprint() -> (stationNames: [String], lineNames: [String], segmentKeys: [String], distanceKm: Double) {
        let derived = footprint(from: rideLogs)
        return (derived.stationNames, derived.lineNames, [], 0)
    }

    @discardableResult
    func archiveCurrentPass(
        customTitle: String? = nil,
        note: String = "",
        resetForNewPass: Bool = true
    ) -> ArchivedMetroPass? {
        guard purchasedPass.isRegistered || !rideLogs.isEmpty else {
            return nil
        }

        let summary = purchasedPassSummary()
        let derived = footprint(from: rideLogs)
        let monthLabel = purchasedPass.activationDate.formatted(
            .dateTime.year().month().locale(Locale(identifier: "zh_CN"))
        )
        let trimmedTitle = customTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let resolvedTitle = trimmedTitle.isEmpty
            ? "\(monthLabel) · \(purchasedPass.totalRides)次卡"
            : trimmedTitle

        let archived = ArchivedMetroPass(
            title: resolvedTitle,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines),
            totalRides: purchasedPass.totalRides,
            usedRides: summary.usedRides,
            price: purchasedPass.price,
            activationDate: purchasedPass.activationDate,
            expirationDate: purchasedPass.expirationDate,
            validDays: purchasedPass.validDays,
            archivedAt: .now,
            passBusCashCost: summary.passBusCashCost,
            normalMetroTotal: summary.normalMetroTotal,
            normalTotalWithBus: summary.normalTotalWithBus,
            netSavingsVsPass: summary.netSavingsVsPass,
            isBrokenEven: summary.isBrokenEven,
            visitedStationNames: derived.stationNames,
            riddenLineNames: derived.lineNames,
            checkedSegmentKeys: [],
            rideLogs: rideLogs
        )

        archivedPasses.insert(archived, at: 0)
        if resetForNewPass {
            purchasedPass = PurchasedMetroPass()
            rideLogs.removeAll()
        }
        save()
        return archived
    }

    func updateArchivedPass(id: ArchivedMetroPass.ID, title: String, note: String) {
        guard let idx = archivedPasses.firstIndex(where: { $0.id == id }) else { return }
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedTitle.isEmpty {
            archivedPasses[idx].title = trimmedTitle
        }
        archivedPasses[idx].note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        save()
    }

    func updateArchivedPassRide(passID: ArchivedMetroPass.ID, updatedRide: PassRideRecord) {
        guard let pIdx = archivedPasses.firstIndex(where: { $0.id == passID }),
              let rIdx = archivedPasses[pIdx].rideLogs.firstIndex(where: { $0.id == updatedRide.id }) else { return }
        var clean = updatedRide
        clean.actualLineNames = fullMap.orderLinesForTrip(
            updatedRide.actualLineNames,
            originName: updatedRide.originName,
            destName: updatedRide.destName,
            viaStationNames: updatedRide.viaStationNames
        )
        archivedPasses[pIdx].rideLogs[rIdx] = clean
        let derived = footprint(from: archivedPasses[pIdx].rideLogs)
        archivedPasses[pIdx].visitedStationNames = derived.stationNames
        archivedPasses[pIdx].riddenLineNames = derived.lineNames
        _ = syncRideToFullMap(clean)
        save()
    }

    func deleteArchivedPass(id: ArchivedMetroPass.ID) {
        archivedPasses.removeAll { $0.id == id }
        save()
    }

    // MARK: - Single-File Offline Backup & Cross-Device Restore

    func makePersistedData(timestamp: Date? = .now) -> MetroPersistedData {
        MetroPersistedData(
            calcOriginName: network.station(for: calcOriginID)?.name ?? "人民广场",
            calcDestName: network.station(for: calcDestID)?.name ?? "张江高科",
            calcFareOffset: calcFareOffset,
            passInputMode: passInputMode,
            passOriginName: network.station(for: passOriginID)?.name ?? "人民广场",
            passDestName: network.station(for: passDestID)?.name ?? "张江高科",
            passFareOffset: passFareOffset,
            manualFare: manualFare,
            monthlyRides: monthlyRides,
            overflowStrategy: overflowStrategy,
            busMode: busMode,
            busPerTrip: busPerTrip,
            busMonthlyCount: busMonthlyCount,
            busFare: busFare,
            savedProfiles: savedProfiles,
            recentQueries: recentQueries,
            passSnapshots: passSnapshots,
            purchasedPass: purchasedPass,
            rideLogs: rideLogs,
            checkedInSegments: checkedInSegments.sorted(),
            currentPassCheckedSegments: currentPassCheckedSegments.sorted(),
            archivedPasses: archivedPasses,
            trainCheckIns: trainCheckIns,
            preferences: preferences,
            lastSavedAt: timestamp ?? lastSavedAt
        )
    }

    func exportBackup(
        at time: Date = .now,
        to url: URL = MetroBackup.defaultURL
    ) throws -> MetroBackupSummary {
        let exportedData = makePersistedData(timestamp: time)
        let backup = MetroBackup(
            formatVersion: MetroBackup.currentFormatVersion,
            exportedAt: time,
            data: exportedData
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let encoded = try encoder.encode(backup)

        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try encoded.write(to: url, options: MetroBackup.secureWriteOptions)
        return MetroBackupSummary(backup: backup, fileSizeBytes: encoded.count)
    }

    func restoreBackup(_ backup: MetroBackup) throws {
        applyPersistedData(backup.data)
        try commitToDisk(makePersistedData(timestamp: .now), ignoreLoadError: true)
        loadError = nil
    }

    // MARK: - Atomic Local File Persistence

    func reloadFromDisk() {
        do {
            let encoded = try Data(contentsOf: storageFileURL)
            let decoded = try JSONDecoder().decode(MetroPersistedData.self, from: encoded)
            applyPersistedData(decoded)
            localStorageFileSizeBytes = encoded.count
            loadError = nil
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            loadError = nil
            migrateLegacyUserDefaultsIfNeeded()
        } catch {
            loadError = MetroBackupError.localDataCorrupted.localizedDescription
        }
    }

    private func migrateLegacyUserDefaultsIfNeeded() {
        guard let data = UserDefaults.standard.data(forKey: legacyDefaultsKey),
              let snap = try? JSONDecoder().decode(LegacyDefaultsSnapshot.self, from: data) else {
            // Write initial local file so storage status shows live file immediately
            try? commitToDisk(makePersistedData(timestamp: .now), ignoreLoadError: true)
            return
        }
        let migrated = MetroPersistedData(
            calcOriginName: snap.calcOriginName,
            calcDestName: snap.calcDestName,
            calcFareOffset: snap.calcFareOffset,
            passInputMode: snap.passInputMode,
            passOriginName: snap.passOriginName,
            passDestName: snap.passDestName,
            passFareOffset: snap.passFareOffset,
            manualFare: snap.manualFare,
            monthlyRides: snap.monthlyRides,
            overflowStrategy: snap.overflowStrategy,
            busMode: snap.busMode,
            busPerTrip: snap.busPerTrip,
            busMonthlyCount: snap.busMonthlyCount,
            busFare: snap.busFare,
            savedProfiles: [],
            recentQueries: [],
            passSnapshots: [],
            lastSavedAt: .now
        )
        applyPersistedData(migrated)
        try? commitToDisk(migrated, ignoreLoadError: true)
    }

    private func applyPersistedData(_ snap: MetroPersistedData) {
        isLoading = true
        defer { isLoading = false }
        if let id = network.stationID(named: snap.calcOriginName) { calcOriginID = id }
        if let id = network.stationID(named: snap.calcDestName) { calcDestID = id }
        calcFareOffset = max(-5, min(5, snap.calcFareOffset))
        passInputMode = snap.passInputMode
        if let id = network.stationID(named: snap.passOriginName) { passOriginID = id }
        if let id = network.stationID(named: snap.passDestName) { passDestID = id }
        passFareOffset = max(-5, min(5, snap.passFareOffset))
        manualFare = max(3, min(20, snap.manualFare))
        monthlyRides = max(1, min(150, snap.monthlyRides))
        overflowStrategy = snap.overflowStrategy
        busMode = snap.busMode
        busPerTrip = snap.busPerTrip
        busMonthlyCount = max(0, min(200, snap.busMonthlyCount))
        busFare = max(1, min(4, snap.busFare))
        savedProfiles = snap.savedProfiles
        recentQueries = snap.recentQueries
        passSnapshots = snap.passSnapshots
        purchasedPass = snap.purchasedPass
        rideLogs = snap.rideLogs.map { ride in
            guard ride.actualLineNames.count > 1 else { return ride }
            var fixed = ride
            fixed.actualLineNames = fullMap.orderLinesForTrip(
                ride.actualLineNames,
                originName: ride.originName,
                destName: ride.destName,
                viaStationNames: ride.viaStationNames
            )
            return fixed
        }
        checkedInSegments = Set(snap.checkedInSegments.filter { fullMap.segmentByKey[$0] != nil })
        currentPassCheckedSegments = Set(snap.currentPassCheckedSegments.filter { fullMap.segmentByKey[$0] != nil })
        archivedPasses = snap.archivedPasses
        trainCheckIns = snap.trainCheckIns
        sortTrainCheckIns()
        if checkedInSegments.isEmpty && (!rideLogs.isEmpty || !archivedPasses.isEmpty) {
            for ride in rideLogs {
                _ = syncRideToFullMap(ride)
            }
            for pass in archivedPasses {
                for ride in pass.rideLogs {
                    _ = syncRideToFullMap(ride)
                }
            }
        }
        preferences = snap.preferences
        lastSavedAt = snap.lastSavedAt
    }

    private func save() {
        guard !isLoading else { return }
        let now = Date.now
        let payload = makePersistedData(timestamp: now)
        do {
            try commitToDisk(payload)
            lastSavedAt = now
        } catch {
            // Keep in-memory state intact if disk temporarily unavailable
        }
    }

    private func commitToDisk(_ payload: MetroPersistedData, ignoreLoadError: Bool = false) throws {
        guard ignoreLoadError || loadError == nil else {
            throw MetroBackupError.localDataCorrupted
        }
        var directory = storageFileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if excludeFromBackup {
            var properties = URLResourceValues()
            properties.isExcludedFromBackup = true
            try? directory.setResourceValues(properties)
        }
        let encoded = try JSONEncoder().encode(payload)
        try encoded.write(to: storageFileURL, options: MetroBackup.secureWriteOptions)
        localStorageFileSizeBytes = encoded.count
        lastSavedAt = payload.lastSavedAt
    }
}
