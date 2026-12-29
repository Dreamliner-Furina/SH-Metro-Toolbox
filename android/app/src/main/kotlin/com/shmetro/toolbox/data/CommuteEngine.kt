package com.shmetro.toolbox.data

import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import java.time.Instant
import java.time.ZoneId
import java.util.Locale
import java.util.UUID
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Pure Kotlin core billing, pass-tracking, full-network check-in, and backup serialization engine.
 * Exact 1:1 mathematical and behavioral parity with the iOS/macOS `CommuteStore`.
 */
class CommuteEngine(
    val network: MetroCompactNetwork,
    val fullMap: MetroFullMapNetwork
) {
    val json = Json {
        ignoreUnknownKeys = true
        encodeDefaults = true
        prettyPrint = true
        isLenient = true
    }

    // MARK: - Route & Fare Helpers

    fun calcRoute(data: MetroPersistedData): MetroRouteResult? {
        val oId = network.stationID(data.calcOriginName) ?: 0
        val dId = network.stationID(data.calcDestName) ?: min(1, max(0, network.stations.size - 1))
        return network.shortestRoute(oId, dId)
    }

    fun calcEffectiveFare(data: MetroPersistedData): Int =
        max(3, (calcRoute(data)?.fare2026 ?: 6) + data.calcFareOffset)

    fun passRoute(data: MetroPersistedData): MetroRouteResult? {
        val oId = network.stationID(data.passOriginName) ?: 0
        val dId = network.stationID(data.passDestName) ?: min(1, max(0, network.stations.size - 1))
        return network.shortestRoute(oId, dId)
    }

    fun passEffectiveFare(data: MetroPersistedData): Double = when (data.passInputMode) {
        PassInputMode.STATION -> max(3, (passRoute(data)?.fare2026 ?: 6) + data.passFareOffset).toDouble()
        PassInputMode.MANUAL -> data.manualFare.coerceIn(3.0, 20.0)
    }

    fun isBusActive(data: MetroPersistedData): Boolean = when (data.busMode) {
        BusTransferMode.NONE -> false
        BusTransferMode.PER_TRIP -> data.busPerTrip > 0.0
        BusTransferMode.MONTHLY -> data.busMonthlyCount > 0
    }

    fun passRouteTitle(data: MetroPersistedData): String = when (data.passInputMode) {
        PassInputMode.STATION -> "${data.passOriginName} ↔ ${data.passDestName}"
        PassInputMode.MANUAL -> "自定义均价 ¥${formatYuan(passEffectiveFare(data))}/次"
    }

    fun busModeSummary(data: MetroPersistedData): String {
        if (!isBusActive(data)) return "无公交接驳"
        return when (data.busMode) {
            BusTransferMode.NONE -> "无公交接驳"
            BusTransferMode.PER_TRIP -> when (data.busPerTrip) {
                0.5 -> "单程接驳 0.5次/趟 · ¥${data.busFare.toInt()}公交"
                1.0 -> "单端往返 1次/趟 · ¥${data.busFare.toInt()}公交"
                2.0 -> "两端接驳 2次/趟 · ¥${data.busFare.toInt()}公交"
                else -> "每趟 ${formatYuan(data.busPerTrip)} 次 · ¥${data.busFare.toInt()}公交"
            }
            BusTransferMode.MONTHLY -> "每月 ${data.busMonthlyCount} 次换乘 · ¥${data.busFare.toInt()}公交"
        }
    }

    // MARK: - Exact Official 2026.12.01 Billing Formulas

    fun effectiveBusTransfers(data: MetroPersistedData, rides: Int): Double {
        if (rides <= 0) return 0.0
        return when (data.busMode) {
            BusTransferMode.NONE -> 0.0
            BusTransferMode.PER_TRIP -> min(2.0 * rides, max(0.0, data.busPerTrip * rides))
            BusTransferMode.MONTHLY -> min(2.0 * rides, max(0.0, data.busMonthlyCount.toDouble()))
        }
    }

    fun regularBreakdown(
        data: MetroPersistedData,
        rides: Int,
        fare: Double,
        busTransfers: Double? = null
    ): RegularCostBreakdown {
        if (rides <= 0) {
            return RegularCostBreakdown(0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0)
        }
        val effBus = min(2.0 * rides, max(0.0, busTransfers ?: effectiveBusTransfers(data, rides)))
        val mBefore = effBus / 2.0
        val mAfter = effBus / 2.0

        val metroRaw = rides * fare
        val metroAfterTransfer = max(0.0, metroRaw - mBefore * min(1.0, fare))
        val metroCost = if (metroAfterTransfer <= 90.0) {
            metroAfterTransfer
        } else {
            90.0 + (metroAfterTransfer - 90.0) * 0.9
        }

        val busRaw = effBus * data.busFare
        val busCost = max(0.0, busRaw - mAfter * min(1.0, data.busFare))

        val noTransferMetro = if (metroRaw <= 90.0) metroRaw else 90.0 + (metroRaw - 90.0) * 0.9
        val transferSaved = max(0.0, (noTransferMetro + busRaw) - (metroCost + busCost))

        return RegularCostBreakdown(
            total = metroCost + busCost,
            metroCost = metroCost,
            busCost = busCost,
            busRaw = busRaw,
            transferSaved = transferSaved,
            effectiveBusTransfers = effBus,
            metroAfterTransfer = metroAfterTransfer
        )
    }

    data class PassCostResult(
        val total: Double,
        val metroCost: Double,
        val busCost: Double,
        val overflowMetroCost: Double
    )

    fun passCostBreakdown(
        data: MetroPersistedData,
        tier: MetroPassTier,
        rides: Int,
        fare: Double,
        strategy: OverflowStrategy = data.overflowStrategy
    ): PassCostResult {
        val mBus = effectiveBusTransfers(data, rides)
        if (rides <= 0) return PassCostResult(tier.price, tier.price, 0.0, 0.0)

        if (rides <= tier.rides) {
            val busCost = mBus * data.busFare
            return PassCostResult(tier.price + busCost, tier.price, busCost, 0.0)
        }

        val excess = rides - tier.rides
        val mBusCovered = mBus * (tier.rides.toDouble() / rides.toDouble())
        val mBusExcess = mBus - mBusCovered
        val coveredBusCost = mBusCovered * data.busFare

        if (strategy == OverflowStrategy.REBUY) {
            val busPerRide = mBus / rides.toDouble()
            val rem = optimalRemainderDP(data, excess, fare, busPerRide)
            return PassCostResult(
                total = tier.price + coveredBusCost + rem.first,
                metroCost = tier.price + rem.second,
                busCost = coveredBusCost + rem.third,
                overflowMetroCost = rem.second
            )
        }

        val ov = regularBreakdown(data, excess, fare, mBusExcess)
        return PassCostResult(
            total = tier.price + coveredBusCost + ov.total,
            metroCost = tier.price + ov.metroCost,
            busCost = coveredBusCost + ov.busCost,
            overflowMetroCost = ov.metroCost
        )
    }

    private fun optimalRemainderDP(
        data: MetroPersistedData,
        excess: Int,
        fare: Double,
        busPerRide: Double
    ): Triple<Double, Double, Double> {
        if (excess <= 0) return Triple(0.0, 0.0, 0.0)
        val dp = Array(excess + 1) { Triple(0.0, 0.0, 0.0) }
        for (i in 1..excess) {
            val reg = regularBreakdown(data, i, fare, i * busPerRide)
            var best = Triple(reg.total, reg.metroCost, reg.busCost)
            for (tier in MetroPassTier.entries) {
                val covered = min(i, tier.rides)
                val prev = if (i <= tier.rides) dp[0] else dp[i - tier.rides]
                val covBus = covered * busPerRide * data.busFare
                val tot = tier.price + covBus + prev.first
                if (tot < best.first - 1e-6) {
                    best = Triple(tot, tier.price + prev.second, covBus + prev.third)
                }
            }
            dp[i] = best
        }
        return dp[excess]
    }

    fun breakEvenRides(data: MetroPersistedData, tier: MetroPassTier, fare: Double): Int? {
        for (n in 1..tier.rides) {
            val passTot = passCostBreakdown(data, tier, n, fare, OverflowStrategy.REGULAR).total
            val regTot = regularBreakdown(data, n, fare).total
            if (passTot < regTot - 1e-6) return n
        }
        return null
    }

    fun evaluate(
        data: MetroPersistedData,
        rides: Int = data.monthlyRides,
        fare: Double = passEffectiveFare(data)
    ): CommuteEvaluationSummary {
        val n = max(1, rides)
        val busOn = isBusActive(data)
        val reg = regularBreakdown(data, n, fare)
        val rawTotal = n * fare + reg.busRaw

        val avgPre = reg.metroAfterTransfer / n.toDouble()
        val discThresholdN = if (avgPre > 0) ceil(90.0 / avgPre).toInt() else 999
        val regNote = when {
            busOn -> String.format(
                Locale.US,
                "地铁 ¥%.1f + 公交 ¥%.1f（换乘省 ¥%.1f）",
                reg.metroCost, reg.busCost, reg.transferSaved
            )
            reg.metroAfterTransfer > 90.0 -> "已触发满 90 元 9 折（约第 ${discThresholdN} 次起）"
            else -> String.format(Locale.US, "未满 90 元，距 9 折还差 ¥%.1f", 90.0 - reg.metroAfterTransfer)
        }

        val regEval = PlanEvaluation(
            id = "regular",
            tier = null,
            title = if (busOn) "不买次卡（9折+换乘）" else "不买次卡（满90元9折）",
            shortTitle = if (busOn) "常规联乘" else "常规9折",
            subtitle = if (busOn) "交通卡/随申码 · 享换乘-1元" else "按次扣费 · 满90元后9折",
            tintHex = 0xFF1B558A,
            total = reg.total,
            metroCost = reg.metroCost,
            busCost = reg.busCost,
            transferSaved = reg.transferSaved,
            overflowMetroCost = 0.0,
            unitCost = reg.total / n.toDouble(),
            breakEvenRides = null,
            detailNote = regNote
        )

        val passEvals = MetroPassTier.entries.map { tier ->
            val bd = passCostBreakdown(data, tier, n, fare)
            val be = breakEvenRides(data, tier, fare)
            val busSuffix = if (busOn) String.format(Locale.US, " · 公交全价 ¥%.0f", bd.busCost) else ""
            val note = when {
                n < tier.rides -> "余 ${tier.rides - n} 次未用$busSuffix"
                n == tier.rides -> "恰好用满套餐最低单价$busSuffix"
                else -> String.format(Locale.US, "超出 %d 次，地铁补差 ¥%.1f%s", n - tier.rides, bd.overflowMetroCost, busSuffix)
            }
            PlanEvaluation(
                id = tier.name.lowercase(Locale.US),
                tier = tier,
                title = "${tier.displayName}（¥${tier.price.toInt()}）",
                shortTitle = tier.displayName,
                subtitle = String.format(Locale.US, "满用 ¥%.2f/次 · 30自然日有效", tier.fullUnitPrice),
                tintHex = tier.tintHex,
                total = bd.total,
                metroCost = bd.metroCost,
                busCost = bd.busCost,
                transferSaved = 0.0,
                overflowMetroCost = bd.overflowMetroCost,
                unitCost = bd.total / n.toDouble(),
                breakEvenRides = be,
                detailNote = note
            )
        }

        val all = listOf(regEval) + passEvals
        val best = all.minWithOrNull { a, b ->
            if (a.total < b.total - 1e-6) -1 else if (b.total < a.total - 1e-6) 1 else 0
        } ?: regEval

        return CommuteEvaluationSummary(all, best, regEval, reg, rawTotal, busOn)
    }

    fun priceHikeComparison(data: MetroPersistedData): PriceHikeComparison? {
        if (data.passInputMode != PassInputMode.STATION) return null
        val route = passRoute(data) ?: return null
        val n = max(1, data.monthlyRides)
        val effBus = effectiveBusTransfers(data, n)
        val mBefore = effBus / 2.0
        val mAfter = effBus / 2.0
        val oldFare = route.fareOld.toDouble()
        val oldMetroPre = max(0.0, n * oldFare - mBefore * min(1.0, oldFare))
        val oldMetro = if (oldMetroPre <= 70.0) oldMetroPre else 70.0 + (oldMetroPre - 70.0) * 0.9
        val oldBus = max(0.0, effBus * data.busFare - mAfter * min(1.0, data.busFare))
        val oldTotal = oldMetro + oldBus

        val eval = evaluate(data)
        val rawHike = eval.regularPlan.total - oldTotal
        val netDelta = eval.bestPlan.total - oldTotal
        val hedged = max(0.0, rawHike - netDelta)
        val pct = if (rawHike > 0.1) min(100, ((hedged / rawHike) * 100.0).roundToInt()) else 0

        return PriceHikeComparison(oldTotal, eval.regularPlan.total, eval.bestPlan.total, hedged, pct, netDelta)
    }

    // MARK: - Purchased Pass Usage Summary (2026.12.01 Chronological Accounting)

    fun purchasedPassSummary(
        data: MetroPersistedData,
        nowMillis: Long = System.currentTimeMillis(),
        zone: ZoneId = ZoneId.systemDefault()
    ): PurchasedPassUsageSummary {
        val chronological = data.rideLogs.sortedBy { it.date }
        val monthlyMetroPool = HashMap<Int, Double>()
        var rawMetroTotal = 0.0
        var normalMetroTotal = 0.0
        var normalBusTotal = 0.0
        var passBusCashCost = 0.0
        var beforeTransferSaved = 0.0
        var afterTransferSaved = 0.0
        var monthDiscountSaved = 0.0
        val perRideNormalMetro = HashMap<String, Double>()

        for (ride in chronological) {
            val rawMetro = max(3, ride.singleFare).toDouble()
            rawMetroTotal += rawMetro

            val beforeSaved = if (ride.hasBusBefore) min(1.0, rawMetro) else 0.0
            beforeTransferSaved += beforeSaved
            val metroIntoPool = max(0.0, rawMetro - beforeSaved)

            val ld = Instant.ofEpochMilli(ride.date).atZone(zone).toLocalDate()
            val monthKey = ld.year * 100 + ld.monthValue
            val prevPool = monthlyMetroPool[monthKey] ?: 0.0
            val newPool = prevPool + metroIntoPool
            monthlyMetroPool[monthKey] = newPool

            val paidMetro = when {
                newPool <= 90.0 -> metroIntoPool
                prevPool >= 90.0 -> metroIntoPool * 0.9
                else -> (90.0 - prevPool) + (newPool - 90.0) * 0.9
            }
            monthDiscountSaved += max(0.0, metroIntoPool - paidMetro)
            normalMetroTotal += paidMetro
            perRideNormalMetro[ride.id] = paidMetro

            val afterSaved = if (ride.hasBusAfter) min(1.0, ride.busFare) else 0.0
            afterTransferSaved += afterSaved
            val normalBus = (if (ride.hasBusBefore) ride.busFare else 0.0) +
                (if (ride.hasBusAfter) max(0.0, ride.busFare - afterSaved) else 0.0)
            val passBus = ride.busSegmentCount * ride.busFare
            normalBusTotal += normalBus
            passBusCashCost += passBus
        }

        val normalTotalWithBus = normalMetroTotal + normalBusTotal
        val effectiveRecovered = max(0.0, normalTotalWithBus - passBusCashCost)
        val used = data.rideLogs.size
        val total = max(1, data.purchasedPass.totalRides)

        return PurchasedPassUsageSummary(
            totalRides = total,
            usedRides = used,
            remainingRides = max(0, total - used),
            overflowRides = max(0, used - total),
            remainingDays = data.purchasedPass.remainingDays(nowMillis, zone),
            validDays = data.purchasedPass.validDays,
            passPrice = data.purchasedPass.price,
            passBusCashCost = passBusCashCost,
            rawMetroTotal = rawMetroTotal,
            normalMetroTotal = normalMetroTotal,
            normalBusTotal = normalBusTotal,
            normalTotalWithBus = normalTotalWithBus,
            beforeTransferSaved = beforeTransferSaved,
            afterTransferSaved = afterTransferSaved,
            monthDiscountSaved = monthDiscountSaved,
            effectivePassRecovered = effectiveRecovered,
            perRideNormalMetro = perRideNormalMetro
        )
    }

    // MARK: - Full-Network Footprint & Ride Sync

    fun footprintSummary(checkedKeys: Set<String>): MetroFootprintSummary {
        var distanceKm = 0.0
        val stationIDs = HashSet<Int>()
        val lineCounts = HashMap<Int, Int>()

        for (key in checkedKeys) {
            val seg = fullMap.segmentByKey[key] ?: continue
            distanceKm += seg.distanceKm
            stationIDs.add(seg.fromID)
            stationIDs.add(seg.toID)
            lineCounts[seg.lineID] = (lineCounts[seg.lineID] ?: 0) + 1
        }

        val completedLines = HashSet<Int>()
        for (line in fullMap.lines) {
            val total = fullMap.segments(line.id).size
            if (total > 0 && (lineCounts[line.id] ?: 0) >= total) {
                completedLines.add(line.id)
            }
        }

        return MetroFootprintSummary(
            checkedSegmentCount = checkedKeys.size,
            totalSegmentCount = fullMap.allSegments.size,
            checkedDistanceKm = distanceKm,
            totalDistanceKm = fullMap.totalNetworkDistanceKm,
            visitedStationIDs = stationIDs,
            riddenLineIDs = lineCounts.keys.toSet(),
            completedLineIDs = completedLines
        )
    }

    fun footprintFromRides(rides: List<PassRideRecord>): Pair<List<String>, List<String>> {
        val stationIDSet = HashSet<Int>()
        val fallbackStations = mutableListOf<String>()
        val lineIDSet = HashSet<Int>()
        val fallbackLines = mutableListOf<String>()

        fun addStation(name: String) {
            val clean = name.trim()
            if (clean.isEmpty()) return
            val sid = fullMap.stationID(clean)
            if (sid != null) stationIDSet.add(sid)
            else if (clean !in fallbackStations) fallbackStations.add(clean)
        }

        fun addLine(name: String) {
            val clean = name.trim()
            if (clean.isEmpty()) return
            val lid = fullMap.lineID(clean)
            if (lid != null) lineIDSet.add(lid)
            else if (clean !in fallbackLines) fallbackLines.add(clean)
        }

        for (ride in rides) {
            addStation(ride.originName)
            addStation(ride.destName)
            ride.viaStationNames.forEach { addStation(it) }

            if (ride.actualLineNames.isNotEmpty()) {
                ride.actualLineNames.forEach { addLine(it) }
            } else {
                val oId = fullMap.stationID(ride.originName)
                val dId = fullMap.stationID(ride.destName)
                val oSt = oId?.let { fullMap.station(it) }
                val dSt = dId?.let { fullMap.station(it) }
                if (oSt != null && dSt != null) {
                    val common = oSt.lineIDs.toSet().intersect(dSt.lineIDs.toSet())
                    if (common.size == 1) lineIDSet.add(common.first())
                }
            }
        }

        val orderedLines = fullMap.lines.filter { it.id in lineIDSet }.map { it.name } + fallbackLines
        val orderedStations = stationIDSet.sorted().mapNotNull { fullMap.station(it)?.name } + fallbackStations
        return orderedStations to orderedLines
    }

    fun rideSegmentKeys(ride: PassRideRecord): Set<String> =
        fullMap.segmentsForRide(
            originName = ride.originName,
            destName = ride.destName,
            actualLineNames = ride.actualLineNames,
            viaStationNames = ride.viaStationNames
        ).map { it.key }.toSet()

    fun sortTrainCheckIns(records: List<TrainCheckInRecord>): List<TrainCheckInRecord> {
        val order = MetroFleetDatabase.lineNamesOrdered
        return records.sortedWith { lhs, rhs ->
            val li = order.indexOf(lhs.lineName).let { if (it == -1) 999 else it }
            val ri = order.indexOf(rhs.lineName).let { if (it == -1) 999 else it }
            if (li != ri) return@sortedWith li.compareTo(ri)
            if (lhs.lineName != rhs.lineName) return@sortedWith lhs.lineName.compareTo(rhs.lineName)
            MetroFleetDatabase.naturalCompare(lhs.trainNumber, rhs.trainNumber)
        }
    }

    // MARK: - Pure State Mutations (Return updated MetroPersistedData)

    fun addRideRecord(
        data: MetroPersistedData,
        originName: String,
        destName: String,
        singleFare: Int,
        hasBusBefore: Boolean,
        hasBusAfter: Boolean,
        busFare: Double,
        dateMillis: Long = System.currentTimeMillis(),
        roundTrip: Boolean = false,
        actualLineNames: List<String> = emptyList(),
        viaStationNames: List<String> = emptyList()
    ): MetroPersistedData {
        val cleanFare = singleFare.coerceIn(3, 30)
        val cleanBus = busFare.coerceIn(1.0, 10.0)
        var resolvedLines = fullMap.orderLinesForTrip(actualLineNames, originName, destName, viaStationNames)
        if (resolvedLines.isEmpty()) {
            val oSt = network.stationID(originName)?.let { network.station(it) }
            val dSt = network.stationID(destName)?.let { network.station(it) }
            if (oSt != null && dSt != null) {
                val common = oSt.lineIDs.toSet().intersect(dSt.lineIDs.toSet())
                if (common.size == 1) {
                    network.line(common.first())?.name?.let { resolvedLines = listOf(it) }
                }
            }
        }

        val outbound = PassRideRecord(
            date = dateMillis,
            originName = originName,
            destName = destName,
            singleFare = cleanFare,
            hasBusBefore = hasBusBefore,
            hasBusAfter = hasBusAfter,
            busFare = cleanBus,
            actualLineNames = resolvedLines,
            viaStationNames = viaStationNames
        )

        val newRides = data.rideLogs.toMutableList()
        val checked = data.checkedInSegments.toMutableSet()
        newRides.add(0, outbound)
        checked.addAll(rideSegmentKeys(outbound))

        if (roundTrip) {
            val revVia = viaStationNames.reversed()
            val revLines = fullMap.orderLinesForTrip(resolvedLines.reversed(), destName, originName, revVia)
            val inbound = PassRideRecord(
                date = dateMillis + 60_000L,
                originName = destName,
                destName = originName,
                singleFare = cleanFare,
                hasBusBefore = hasBusAfter,
                hasBusAfter = hasBusBefore,
                busFare = cleanBus,
                actualLineNames = revLines,
                viaStationNames = revVia
            )
            newRides.add(0, inbound)
            checked.addAll(rideSegmentKeys(inbound))
        }

        newRides.sortByDescending { it.date }
        val updatedPass = if (!data.purchasedPass.isRegistered) {
            data.purchasedPass.copy(isRegistered = true)
        } else {
            data.purchasedPass
        }
        return data.copy(
            purchasedPass = updatedPass,
            rideLogs = newRides,
            checkedInSegments = checked.sorted()
        )
    }

    fun quickRepeatRide(
        data: MetroPersistedData,
        source: PassRideRecord,
        reverse: Boolean,
        nowMillis: Long = System.currentTimeMillis()
    ): Pair<MetroPersistedData, PassRideRecord> {
        val nextOrigin = if (reverse) source.destName else source.originName
        val nextDest = if (reverse) source.originName else source.destName
        val nextVia = if (reverse) source.viaStationNames.reversed() else source.viaStationNames
        val nextLines = fullMap.orderLinesForTrip(
            if (reverse) source.actualLineNames.reversed() else source.actualLineNames,
            nextOrigin,
            nextDest,
            nextVia
        )
        val next = PassRideRecord(
            date = nowMillis,
            originName = nextOrigin,
            destName = nextDest,
            singleFare = max(3, source.singleFare),
            hasBusBefore = if (reverse) source.hasBusAfter else source.hasBusBefore,
            hasBusAfter = if (reverse) source.hasBusBefore else source.hasBusAfter,
            busFare = source.busFare.coerceIn(1.0, 10.0),
            actualLineNames = nextLines,
            viaStationNames = nextVia
        )
        val newRides = (listOf(next) + data.rideLogs).sortedByDescending { it.date }
        val checked = data.checkedInSegments.toMutableSet().apply { addAll(rideSegmentKeys(next)) }
        val updatedPass = if (!data.purchasedPass.isRegistered) data.purchasedPass.copy(isRegistered = true) else data.purchasedPass
        return data.copy(
            purchasedPass = updatedPass,
            rideLogs = newRides,
            checkedInSegments = checked.sorted()
        ) to next
    }

    fun updateRideRecord(data: MetroPersistedData, updated: PassRideRecord): MetroPersistedData {
        val idx = data.rideLogs.indexOfFirst { it.id == updated.id }
        if (idx == -1) return data
        val previous = data.rideLogs[idx]
        val clean = updated.copy(
            singleFare = updated.singleFare.coerceIn(3, 30),
            busFare = updated.busFare.coerceIn(1.0, 10.0),
            actualLineNames = fullMap.orderLinesForTrip(
                updated.actualLineNames,
                updated.originName,
                updated.destName,
                updated.viaStationNames
            )
        )
        val newRides = data.rideLogs.toMutableList()
        newRides[idx] = clean

        val oldKeys = rideSegmentKeys(previous)
        val newKeys = rideSegmentKeys(clean)
        val removedCandidates = oldKeys - newKeys
        val checked = data.checkedInSegments.toMutableSet()

        if (removedCandidates.isNotEmpty()) {
            val stillCovered = HashSet<String>()
            for (other in newRides) {
                if (other.id != clean.id) stillCovered.addAll(rideSegmentKeys(other))
            }
            for (archived in data.archivedPasses) {
                for (other in archived.rideLogs) stillCovered.addAll(rideSegmentKeys(other))
            }
            checked.removeAll(removedCandidates - stillCovered)
        }
        checked.addAll(newKeys)
        newRides.sortByDescending { it.date }
        return data.copy(rideLogs = newRides, checkedInSegments = checked.sorted())
    }

    fun syncAllPassRidesToFullMap(data: MetroPersistedData): Pair<MetroPersistedData, Int> {
        val checked = data.checkedInSegments.toMutableSet()
        val before = checked.size
        for (ride in data.rideLogs) checked.addAll(rideSegmentKeys(ride))
        for (pass in data.archivedPasses) {
            for (ride in pass.rideLogs) checked.addAll(rideSegmentKeys(ride))
        }
        val added = checked.size - before
        return if (added > 0) data.copy(checkedInSegments = checked.sorted()) to added else data to 0
    }

    fun archiveCurrentPass(
        data: MetroPersistedData,
        customTitle: String? = null,
        note: String = "",
        resetForNewPass: Boolean = true,
        nowMillis: Long = System.currentTimeMillis(),
        zone: ZoneId = ZoneId.systemDefault()
    ): Pair<MetroPersistedData, ArchivedMetroPass?> {
        if (!data.purchasedPass.isRegistered && data.rideLogs.isEmpty()) return data to null
        val summary = purchasedPassSummary(data, nowMillis, zone)
        val (stations, lines) = footprintFromRides(data.rideLogs)
        val actDate = data.purchasedPass.activationLocalDate(zone)
        val defaultTitle = "${actDate.year}年${actDate.monthValue}月 · ${data.purchasedPass.totalRides}次卡"
        val resolvedTitle = customTitle?.trim().takeUnless { it.isNullOrEmpty() } ?: defaultTitle

        val archived = ArchivedMetroPass(
            id = UUID.randomUUID().toString().uppercase(Locale.US),
            title = resolvedTitle,
            note = note.trim(),
            totalRides = data.purchasedPass.totalRides,
            usedRides = summary.usedRides,
            price = data.purchasedPass.price,
            activationDate = data.purchasedPass.activationDate,
            expirationDate = data.purchasedPass.expirationDateMillis(zone),
            validDays = data.purchasedPass.validDays,
            archivedAt = nowMillis,
            passBusCashCost = summary.passBusCashCost,
            normalMetroTotal = summary.normalMetroTotal,
            normalTotalWithBus = summary.normalTotalWithBus,
            netSavingsVsPass = summary.netSavingsVsPass,
            isBrokenEven = summary.isBrokenEven,
            visitedStationNames = stations,
            riddenLineNames = lines,
            checkedSegmentKeys = emptyList(),
            rideLogs = data.rideLogs
        )

        val nextArchived = listOf(archived) + data.archivedPasses
        val updated = if (resetForNewPass) {
            data.copy(
                purchasedPass = PurchasedMetroPass(),
                rideLogs = emptyList(),
                archivedPasses = nextArchived
            )
        } else {
            data.copy(archivedPasses = nextArchived)
        }
        return updated to archived
    }

    fun normalizeLoadedData(raw: MetroPersistedData): MetroPersistedData {
        val fixedRides = raw.rideLogs.map { ride ->
            if (ride.actualLineNames.size <= 1) ride
            else ride.copy(
                actualLineNames = fullMap.orderLinesForTrip(
                    ride.actualLineNames,
                    ride.originName,
                    ride.destName,
                    ride.viaStationNames
                )
            )
        }
        val validChecked = raw.checkedInSegments.filter { fullMap.segmentByKey.containsKey(it) }.toMutableSet()
        if (validChecked.isEmpty() && (fixedRides.isNotEmpty() || raw.archivedPasses.isNotEmpty())) {
            fixedRides.forEach { validChecked.addAll(rideSegmentKeys(it)) }
            raw.archivedPasses.forEach { pass -> pass.rideLogs.forEach { validChecked.addAll(rideSegmentKeys(it)) } }
        }
        return raw.copy(
            calcFareOffset = raw.calcFareOffset.coerceIn(-5, 5),
            passFareOffset = raw.passFareOffset.coerceIn(-5, 5),
            manualFare = raw.manualFare.coerceIn(3.0, 20.0),
            monthlyRides = raw.monthlyRides.coerceIn(1, 150),
            busMonthlyCount = raw.busMonthlyCount.coerceIn(0, 200),
            busFare = raw.busFare.coerceIn(1.0, 4.0),
            rideLogs = fixedRides,
            checkedInSegments = validChecked.sorted(),
            trainCheckIns = sortTrainCheckIns(raw.trainCheckIns)
        )
    }

    fun encodeBackup(data: MetroPersistedData, exportedAt: Long = System.currentTimeMillis()): Pair<String, MetroBackupSummary> {
        val backup = MetroBackup(
            formatVersion = MetroBackup.CURRENT_FORMAT_VERSION,
            exportedAt = exportedAt,
            data = data.copy(lastSavedAt = exportedAt)
        )
        val encoded = json.encodeToString(backup)
        return encoded to MetroBackupSummary.from(backup, encoded.toByteArray(Charsets.UTF_8).size)
    }

    fun decodeBackup(rawJson: String): Result<Pair<MetroBackup, MetroBackupSummary>> = runCatching {
        val bytes = rawJson.toByteArray(Charsets.UTF_8)
        require(bytes.size <= MetroBackup.MAX_BYTES) { "备份文件超过 10 MB，无法导入。" }
        val backup = json.decodeFromString<MetroBackup>(rawJson)
        require(backup.formatVersion >= 1) { "这不是有效的申通工具箱备份文件。" }
        require(backup.formatVersion <= MetroBackup.CURRENT_FORMAT_VERSION) {
            "这份备份由更新版本的 App 导出，请先更新应用后再恢复。"
        }
        backup to MetroBackupSummary.from(backup, bytes.size)
    }
}
