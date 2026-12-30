package com.shmetro.toolbox.data

import kotlinx.serialization.KSerializer
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.descriptors.PrimitiveKind
import kotlinx.serialization.descriptors.PrimitiveSerialDescriptor
import kotlinx.serialization.descriptors.SerialDescriptor
import kotlinx.serialization.encoding.Decoder
import kotlinx.serialization.encoding.Encoder
import kotlinx.serialization.json.JsonDecoder
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.doubleOrNull
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import java.util.Locale
import java.util.UUID
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * Serializer compatible with iOS/macOS Swift JSONEncoder default `.deferredToDate`
 * (seconds since Apple Reference Date 2001-01-01T00:00:00Z) so `申通工具箱备份.json`
 * can be seamlessly exchanged between iOS/macOS and Android.
 */
object AppleReferenceDateMillisSerializer : KSerializer<Long> {
    private const val APPLE_REF_EPOCH_SECONDS = 978_307_200.0

    override val descriptor: SerialDescriptor =
        PrimitiveSerialDescriptor("AppleReferenceDateMillis", PrimitiveKind.DOUBLE)

    override fun serialize(encoder: Encoder, value: Long) {
        val appleSeconds = (value / 1000.0) - APPLE_REF_EPOCH_SECONDS
        encoder.encodeDouble(appleSeconds)
    }

    override fun deserialize(decoder: Decoder): Long {
        if (decoder is JsonDecoder) {
            val element = decoder.decodeJsonElement()
            if (element is JsonPrimitive) {
                element.doubleOrNull?.let { num ->
                    return when {
                        num > 100_000_000_000.0 -> num.toLong() // Unix millis
                        num > 1_400_000_000.0 -> (num * 1000.0).toLong() // Unix seconds
                        else -> ((num + APPLE_REF_EPOCH_SECONDS) * 1000.0).toLong() // Apple ref seconds
                    }
                }
                if (element.isString) {
                    runCatching { return Instant.parse(element.content).toEpochMilli() }
                }
            }
        }
        val appleSeconds = decoder.decodeDouble()
        return ((appleSeconds + APPLE_REF_EPOCH_SECONDS) * 1000.0).toLong()
    }
}

typealias AppleDateMillis = @Serializable(with = AppleReferenceDateMillisSerializer::class) Long

// MARK: - Appearance Preferences

/**
 * Safely migrates any legacy iOS/macOS saved `designStyle` ("apple" / "google" / "guYuhe")
 * to `dispatchPanel` so older cross-platform backups always import without error.
 */
object LenientAppDesignStyleSerializer : KSerializer<AppDesignStyle> {
    override val descriptor: SerialDescriptor =
        PrimitiveSerialDescriptor("AppDesignStyle", PrimitiveKind.STRING)

    override fun serialize(encoder: Encoder, value: AppDesignStyle) {
        encoder.encodeString("dispatchPanel")
    }

    override fun deserialize(decoder: Decoder): AppDesignStyle {
        runCatching { decoder.decodeString() }
        return AppDesignStyle.DISPATCH_PANEL
    }
}

@Serializable(with = LenientAppDesignStyleSerializer::class)
enum class AppDesignStyle {
    DISPATCH_PANEL;

    val title: String get() = "继电调度台"
    val tagline: String get() = "浅米色马赛克拼块底板、蚀刻线框与控制盘体工业字形"
}

@Serializable
enum class AppColorSchemeMode(val title: String) {
    @SerialName("light")
    LIGHT("浅米色日间"),
    @SerialName("dark")
    DARK("夜间值班"),
    @SerialName("system")
    SYSTEM("跟随系统")
}

@Serializable
enum class RelayAccentPalette(val title: String, val codeLabel: String) {
    @SerialName("relayBlack")
    RELAY_BLACK("继电炭黑", "REL-00"),
    @SerialName("signalRed")
    SIGNAL_RED("1号线红", "SIG-01"),
    @SerialName("signalGreen")
    SIGNAL_GREEN("开通绿灯", "SIG-02"),
    @SerialName("signalAmber")
    SIGNAL_AMBER("限速琥珀", "LIM-11"),
    @SerialName("signalBlue")
    SIGNAL_BLUE("调度蓝墨", "CTL-08"),
    @SerialName("maglevTeal")
    MAGLEV_TEAL("磁浮信号青", "MAG-01")
}

@Serializable
enum class RelayGridStyle(val title: String) {
    @SerialName("standard")
    STANDARD("标准马赛克"),
    @SerialName("subtle")
    SUBTLE("柔和方格")
}

@Serializable
data class AppPreferences(
    val designStyle: AppDesignStyle = AppDesignStyle.DISPATCH_PANEL,
    val colorScheme: AppColorSchemeMode = AppColorSchemeMode.LIGHT,
    val relayPalette: RelayAccentPalette = RelayAccentPalette.RELAY_BLACK,
    val gridStyle: RelayGridStyle = RelayGridStyle.STANDARD
)

// MARK: - Pass Calculation Enums

@Serializable
enum class MetroPassTier(val rides: Int, val price: Double, val tintHex: Long) {
    @SerialName("p35")
    P35(35, 190.0, 0xFFE67E22),
    @SerialName("p45")
    P45(45, 210.0, 0xFF1F8A4C),
    @SerialName("p60")
    P60(60, 270.0, 0xFF7B3FA0),
    @SerialName("p90")
    P90(90, 390.0, 0xFFD6336C);

    val displayName: String get() = "${rides}次卡"
    val shortName: String get() = "${rides}次"
    val fullUnitPrice: Double get() = price / rides.toDouble()
}

@Serializable
enum class PassInputMode(val label: String) {
    @SerialName("按起止站")
    STATION("按起止站"),
    @SerialName("自定义均价")
    MANUAL("自定义均价")
}

@Serializable
enum class BusTransferMode(val label: String) {
    @SerialName("无公交")
    NONE("无公交"),
    @SerialName("按单次通勤")
    PER_TRIP("按单次通勤"),
    @SerialName("按每月次数")
    MONTHLY("按每月次数")
}

@Serializable
enum class OverflowStrategy(val label: String) {
    @SerialName("常规补差")
    REGULAR("常规补差"),
    @SerialName("续购最优")
    REBUY("续购最优")
}

// MARK: - Purchased Pass & Ride Records

@Serializable
data class PurchasedMetroPass(
    val isRegistered: Boolean = false,
    val totalRides: Int = 45,
    val price: Double = 210.0,
    val activationDate: AppleDateMillis = System.currentTimeMillis(),
    val validDays: Int = 30
) {
    fun activationLocalDate(zone: ZoneId = ZoneId.systemDefault()): LocalDate =
        Instant.ofEpochMilli(activationDate).atZone(zone).toLocalDate()

    fun expirationLocalDate(zone: ZoneId = ZoneId.systemDefault()): LocalDate =
        activationLocalDate(zone).plusDays((max(1, validDays) - 1).toLong())

    fun expirationDateMillis(zone: ZoneId = ZoneId.systemDefault()): Long =
        expirationLocalDate(zone).atStartOfDay(zone).toInstant().toEpochMilli()

    fun daysUntilActivation(nowMillis: Long = System.currentTimeMillis(), zone: ZoneId = ZoneId.systemDefault()): Int {
        val startAct = activationLocalDate(zone)
        val startNow = Instant.ofEpochMilli(nowMillis).atZone(zone).toLocalDate()
        val diff = ChronoUnit.DAYS.between(startAct, startNow).toInt()
        return max(0, -diff)
    }

    fun remainingDays(nowMillis: Long = System.currentTimeMillis(), zone: ZoneId = ZoneId.systemDefault()): Int {
        val startAct = activationLocalDate(zone)
        val startNow = Instant.ofEpochMilli(nowMillis).atZone(zone).toLocalDate()
        val diff = ChronoUnit.DAYS.between(startAct, startNow).toInt()
        if (diff < 0) return max(1, validDays)
        return max(0, max(1, validDays) - diff)
    }

    fun isExpired(nowMillis: Long = System.currentTimeMillis()): Boolean =
        isRegistered && remainingDays(nowMillis) == 0

    fun statusText(nowMillis: Long = System.currentTimeMillis()): String {
        if (!isRegistered) return "待登记"
        val until = daysUntilActivation(nowMillis)
        if (until > 0) return "${until}天后生效"
        if (remainingDays(nowMillis) == 0) return "已过期"
        return "生效中"
    }

    companion object {
        fun suggestedPrice(rides: Int): Double = when (rides) {
            35 -> 190.0
            45 -> 210.0
            60 -> 270.0
            90 -> 390.0
            else -> max(1.0, (rides * 4.5)).roundToInt().toDouble()
        }
    }
}

@Serializable
data class PassRideRecord(
    val id: String = UUID.randomUUID().toString().uppercase(Locale.US),
    val date: AppleDateMillis = System.currentTimeMillis(),
    val originName: String,
    val destName: String,
    val singleFare: Int,
    val hasBusBefore: Boolean = false,
    val hasBusAfter: Boolean = false,
    val busFare: Double = 2.0,
    val actualLineNames: List<String> = emptyList(),
    val viaStationNames: List<String> = emptyList()
) {
    val busSegmentCount: Int
        get() = (if (hasBusBefore) 1 else 0) + (if (hasBusAfter) 1 else 0)

    val busTransferBadge: String?
        get() = when {
            hasBusBefore && hasBusAfter -> "前后公交 -¥2"
            hasBusBefore -> "前段公交 -¥1"
            hasBusAfter -> "后段公交 -¥1"
            else -> null
        }
}

@Serializable
data class TrainCheckInRecord(
    val trainNumber: String,
    val modelCode: String,
    val lineName: String,
    val rideCount: Int = 1,
    val firstRiddenAt: AppleDateMillis = System.currentTimeMillis(),
    val lastRiddenAt: AppleDateMillis = System.currentTimeMillis(),
    val note: String = ""
)

@Serializable
data class ArchivedMetroPass(
    val id: String = UUID.randomUUID().toString().uppercase(Locale.US),
    val title: String,
    val note: String = "",
    val totalRides: Int,
    val usedRides: Int,
    val price: Double,
    val activationDate: AppleDateMillis,
    val expirationDate: AppleDateMillis,
    val validDays: Int,
    val archivedAt: AppleDateMillis = System.currentTimeMillis(),
    val passBusCashCost: Double,
    val normalMetroTotal: Double,
    val normalTotalWithBus: Double,
    val netSavingsVsPass: Double,
    val isBrokenEven: Boolean,
    val visitedStationNames: List<String> = emptyList(),
    val riddenLineNames: List<String> = emptyList(),
    val checkedSegmentKeys: List<String> = emptyList(),
    val rideLogs: List<PassRideRecord> = emptyList()
) {
    val passTotalWithBus: Double get() = price + passBusCashCost

    fun periodText(zone: ZoneId = ZoneId.systemDefault()): String {
        val s = Instant.ofEpochMilli(activationDate).atZone(zone).toLocalDate()
        val e = Instant.ofEpochMilli(expirationDate).atZone(zone).toLocalDate()
        val sStr = String.format(Locale.US, "%04d.%02d.%02d", s.year, s.monthValue, s.dayOfMonth)
        return if (s.year == e.year) {
            val eStr = String.format(Locale.US, "%02d.%02d", e.monthValue, e.dayOfMonth)
            "$sStr – $eStr"
        } else {
            val eStr = String.format(Locale.US, "%04d.%02d.%02d", e.year, e.monthValue, e.dayOfMonth)
            "$sStr – $eStr"
        }
    }
}

@Serializable
data class SavedCommuteProfile(
    val id: String = UUID.randomUUID().toString().uppercase(Locale.US),
    val name: String,
    val passInputMode: PassInputMode,
    val passOriginName: String,
    val passDestName: String,
    val passFareOffset: Int,
    val manualFare: Double,
    val monthlyRides: Int,
    val overflowStrategy: OverflowStrategy,
    val busMode: BusTransferMode,
    val busPerTrip: Double,
    val busMonthlyCount: Int,
    val busFare: Double,
    val updatedAt: AppleDateMillis = System.currentTimeMillis()
) {
    val routeLabel: String
        get() = when (passInputMode) {
            PassInputMode.STATION -> "$passOriginName ↔ $passDestName"
            PassInputMode.MANUAL -> "自定义均价 ¥${formatYuan(manualFare)}"
        }

    val busShortLabel: String
        get() = when (busMode) {
            BusTransferMode.NONE -> "无公交"
            BusTransferMode.PER_TRIP -> if (busPerTrip >= 2.0) "往返公交接驳" else "单程公交接驳"
            BusTransferMode.MONTHLY -> "月换乘 ${busMonthlyCount} 次"
        }
}

@Serializable
data class RecentFareQuery(
    val id: String = UUID.randomUUID().toString().uppercase(Locale.US),
    val originName: String,
    val destName: String,
    val fareOffset: Int = 0,
    val queriedAt: AppleDateMillis = System.currentTimeMillis()
) {
    val routeKey: String get() = "$originName|$destName"
}

@Serializable
data class MonthlyPassSnapshot(
    val id: String = UUID.randomUUID().toString().uppercase(Locale.US),
    val title: String,
    val routeSummary: String,
    val baseFare: Double,
    val monthlyRides: Int,
    val busSummary: String,
    val bestPlanTitle: String,
    val bestCost: Double,
    val regularCost: Double,
    val savings: Double,
    val createdAt: AppleDateMillis = System.currentTimeMillis()
)

@Serializable
data class MetroPersistedData(
    val calcOriginName: String = "人民广场",
    val calcDestName: String = "张江高科",
    val calcFareOffset: Int = 0,
    val passInputMode: PassInputMode = PassInputMode.STATION,
    val passOriginName: String = "人民广场",
    val passDestName: String = "张江高科",
    val passFareOffset: Int = 0,
    val manualFare: Double = 6.0,
    val monthlyRides: Int = 44,
    val overflowStrategy: OverflowStrategy = OverflowStrategy.REGULAR,
    val busMode: BusTransferMode = BusTransferMode.NONE,
    val busPerTrip: Double = 1.0,
    val busMonthlyCount: Int = 44,
    val busFare: Double = 2.0,
    val savedProfiles: List<SavedCommuteProfile> = emptyList(),
    val recentQueries: List<RecentFareQuery> = emptyList(),
    val passSnapshots: List<MonthlyPassSnapshot> = emptyList(),
    val purchasedPass: PurchasedMetroPass = PurchasedMetroPass(),
    val rideLogs: List<PassRideRecord> = emptyList(),
    val checkedInSegments: List<String> = emptyList(),
    val currentPassCheckedSegments: List<String> = emptyList(),
    val archivedPasses: List<ArchivedMetroPass> = emptyList(),
    val trainCheckIns: List<TrainCheckInRecord> = emptyList(),
    val preferences: AppPreferences = AppPreferences(),
    val lastSavedAt: AppleDateMillis? = null
)

@Serializable
data class MetroBackup(
    val formatVersion: Int = CURRENT_FORMAT_VERSION,
    val exportedAt: AppleDateMillis = System.currentTimeMillis(),
    val data: MetroPersistedData
) {
    companion object {
        const val CURRENT_FORMAT_VERSION = 1
        const val FILE_NAME = "申通工具箱备份.json"
        const val MAX_BYTES = 10_000_000
    }
}

data class MetroBackupSummary(
    val exportedAt: Long,
    val purchasedPassText: String,
    val rideLogCount: Int,
    val commuteRouteText: String,
    val monthlyRides: Int,
    val busSummaryText: String,
    val savedProfileCount: Int,
    val recentQueryCount: Int,
    val passSnapshotCount: Int,
    val checkedSegmentCount: Int,
    val archivedPassCount: Int,
    val trainCheckInCount: Int,
    val fileSizeBytes: Int?
) {
    val overviewText: String
        get() = "乘车 ${rideLogCount} 次 · 线路打卡 ${checkedSegmentCount} 段 · 车辆打卡 ${trainCheckInCount} 列 · 留存卡 ${archivedPassCount} 张"

    companion object {
        fun from(backup: MetroBackup, fileSizeBytes: Int? = null): MetroBackupSummary {
            val d = backup.data
            val passText = if (d.purchasedPass.isRegistered) {
                "${d.purchasedPass.totalRides}次卡 · ¥${formatYuan(d.purchasedPass.price)}"
            } else {
                "未登记已购次卡"
            }
            val routeText = when (d.passInputMode) {
                PassInputMode.STATION -> "${d.passOriginName} ↔ ${d.passDestName}"
                PassInputMode.MANUAL -> "自定义均价 ¥${formatYuan(d.manualFare)}"
            }
            val busText = when (d.busMode) {
                BusTransferMode.NONE -> "未启用公交接驳"
                BusTransferMode.PER_TRIP -> if (d.busPerTrip >= 2.0) "往返公交换乘（每次 2 段）" else "单程公交换乘（每次 1 段）"
                BusTransferMode.MONTHLY -> "按月公交换乘 ${d.busMonthlyCount} 次"
            }
            return MetroBackupSummary(
                exportedAt = backup.exportedAt,
                purchasedPassText = passText,
                rideLogCount = d.rideLogs.count(),
                commuteRouteText = routeText,
                monthlyRides = d.monthlyRides,
                busSummaryText = busText,
                savedProfileCount = d.savedProfiles.size,
                recentQueryCount = d.recentQueries.size,
                passSnapshotCount = d.passSnapshots.size,
                checkedSegmentCount = d.checkedInSegments.size,
                archivedPassCount = d.archivedPasses.size,
                trainCheckInCount = d.trainCheckIns.size,
                fileSizeBytes = fileSizeBytes
            )
        }
    }
}

// MARK: - Calculation Output Models

data class RegularCostBreakdown(
    val total: Double,
    val metroCost: Double,
    val busCost: Double,
    val busRaw: Double,
    val transferSaved: Double,
    val effectiveBusTransfers: Double,
    val metroAfterTransfer: Double
)

data class PlanEvaluation(
    val id: String,
    val tier: MetroPassTier?,
    val title: String,
    val shortTitle: String,
    val subtitle: String,
    val tintHex: Long,
    val total: Double,
    val metroCost: Double,
    val busCost: Double,
    val transferSaved: Double,
    val overflowMetroCost: Double,
    val unitCost: Double,
    val breakEvenRides: Int?,
    val detailNote: String
)

data class CommuteEvaluationSummary(
    val plans: List<PlanEvaluation>,
    val bestPlan: PlanEvaluation,
    val regularPlan: PlanEvaluation,
    val regularBreakdown: RegularCostBreakdown,
    val rawTotal: Double,
    val busActive: Boolean
) {
    val savingsVsRegular: Double get() = max(0.0, regularPlan.total - bestPlan.total)
    val annualSavingsVsRegular: Double get() = savingsVsRegular * 12.0
}

data class PriceHikeComparison(
    val oldTotal: Double,
    val newRegularTotal: Double,
    val newBestTotal: Double,
    val hedgedAmount: Double,
    val hedgePercent: Int,
    val netDelta: Double
)

data class PurchasedPassUsageSummary(
    val totalRides: Int,
    val usedRides: Int,
    val remainingRides: Int,
    val overflowRides: Int,
    val remainingDays: Int,
    val validDays: Int,
    val passPrice: Double,
    val passBusCashCost: Double,
    val rawMetroTotal: Double,
    val normalMetroTotal: Double,
    val normalBusTotal: Double,
    val normalTotalWithBus: Double,
    val beforeTransferSaved: Double,
    val afterTransferSaved: Double,
    val monthDiscountSaved: Double,
    val effectivePassRecovered: Double,
    val perRideNormalMetro: Map<String, Double>
) {
    val totalTransferSaved: Double get() = beforeTransferSaved + afterTransferSaved
    val hasBusTransfers: Boolean get() = passBusCashCost > 0.001
    val passTotalWithBus: Double get() = passPrice + passBusCashCost
    val netSavingsVsPass: Double get() = effectivePassRecovered - passPrice
    val isBrokenEven: Boolean get() = effectivePassRecovered >= passPrice && passPrice > 0
    val breakEvenProgress: Double
        get() = if (passPrice > 0) (effectivePassRecovered / passPrice).coerceIn(0.0, 1.0) else 0.0
    val ridesProgress: Double
        get() = if (totalRides > 0) (usedRides.toDouble() / totalRides.toDouble()).coerceIn(0.0, 1.0) else 0.0
}

data class MetroFootprintSummary(
    val checkedSegmentCount: Int,
    val totalSegmentCount: Int,
    val checkedDistanceKm: Double,
    val totalDistanceKm: Double,
    val visitedStationIDs: Set<Int>,
    val riddenLineIDs: Set<Int>,
    val completedLineIDs: Set<Int>
) {
    val segmentProgress: Double
        get() = if (totalSegmentCount > 0) (checkedSegmentCount.toDouble() / totalSegmentCount.toDouble()).coerceIn(0.0, 1.0) else 0.0
}

fun formatYuan(value: Double): String {
    return if (abs(value.roundToInt().toDouble() - value) < 0.001) {
        String.format(Locale.US, "%.0f", value)
    } else {
        String.format(Locale.US, "%.1f", value)
    }
}

fun parseMetroHexColor(hex: String): Long {
    val cleaned = hex.trim().removePrefix("#")
    val rgb = cleaned.toLongOrNull(16) ?: 0x24221EL
    return (0xFF000000L or rgb)
}
