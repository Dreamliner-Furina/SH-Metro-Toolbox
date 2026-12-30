package com.shmetro.toolbox

import com.shmetro.toolbox.data.BusTransferMode
import com.shmetro.toolbox.data.CommuteEngine
import com.shmetro.toolbox.data.MetroCompactNetwork
import com.shmetro.toolbox.data.MetroFleetDatabase
import com.shmetro.toolbox.data.MetroFullMapNetwork
import com.shmetro.toolbox.data.MetroPassTier
import com.shmetro.toolbox.data.MetroPersistedData
import com.shmetro.toolbox.data.OverflowStrategy
import com.shmetro.toolbox.data.PassInputMode
import com.shmetro.toolbox.data.PurchasedMetroPass
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.BeforeClass
import org.junit.Test
import java.io.File

class CoreEngineTest {
    companion object {
        private lateinit var compact: MetroCompactNetwork
        private lateinit var fullMap: MetroFullMapNetwork
        private lateinit var engine: CommuteEngine

        @BeforeClass
        @JvmStatic
        fun setup() {
            val assetsDir = listOf(
                File("src/main/assets"),
                File("app/src/main/assets")
            ).first { it.exists() }

            compact = MetroCompactNetwork(File(assetsDir, "shmetro_compact.json").readText(Charsets.UTF_8))
            fullMap = MetroFullMapNetwork(File(assetsDir, "shmetro_full_map.json").readText(Charsets.UTF_8))
            engine = CommuteEngine(compact, fullMap)
        }
    }

    @Test
    fun networkDatasetsLoadedWithExpectedCounts() {
        assertEquals(19, compact.lines.size)
        assertTrue("Expected >= 400 compact stations, got ${compact.stations.size}", compact.stations.size >= 400)
        assertEquals(24, fullMap.lines.size)
        assertTrue("Expected >= 430 full map stations, got ${fullMap.stations.size}", fullMap.stations.size >= 430)
        assertTrue("Expected >= 520 full map segments, got ${fullMap.allSegments.size}", fullMap.allSegments.size >= 520)
    }

    @Test
    fun fare2026AndShortestRoute() {
        assertEquals(3, MetroCompactNetwork.fare2026(3.8))
        assertEquals(4, MetroCompactNetwork.fare2026(7.5))
        assertEquals(5, MetroCompactNetwork.fare2026(12.0))
        assertEquals(6, MetroCompactNetwork.fare2026(15.5))
        assertEquals(7, MetroCompactNetwork.fare2026(20.0))
        assertEquals(10, MetroCompactNetwork.fare2026(50.0))
        assertEquals(11, MetroCompactNetwork.fare2026(51.0))

        val oId = compact.stationID("人民广场")!!
        val dId = compact.stationID("张江高科")!!
        val route = compact.shortestRoute(oId, dId)
        assertNotNull(route)
        assertTrue(route!!.distanceKm > 10.0)
        assertTrue(route.fare2026 >= 5)
    }

    @Test
    fun orderLinesForTripAutoOrdersJiadingNorthToNanjingEast() {
        val ordered = fullMap.orderLinesForTrip(
            lineNames = listOf("2号线", "11号线"),
            originName = "嘉定北",
            destName = "南京东路"
        )
        assertEquals(listOf("11号线", "2号线"), ordered)
    }

    @Test
    fun rideLoggingAutoSyncsFullMapAndExplorationPercentage() {
        var data = MetroPersistedData(
            purchasedPass = PurchasedMetroPass(isRegistered = true, totalRides = 45, price = 210.0)
        )
        data = engine.addRideRecord(
            data = data,
            originName = "嘉定北",
            destName = "南京东路",
            singleFare = 7,
            hasBusBefore = true,
            hasBusAfter = false,
            busFare = 2.0,
            actualLineNames = listOf("2号线", "11号线")
        )
        assertEquals(1, data.rideLogs.size)
        assertEquals(listOf("11号线", "2号线"), data.rideLogs.first().actualLineNames)
        assertTrue("Ride should auto-light segments on full map", data.checkedInSegments.size >= 15)

        val line11 = fullMap.lineID("11号线")!!
        val pct = fullMap.explorationPercentage(line11, data.checkedInSegments.toSet())
        assertTrue("Expected partial exploration 1..99%, got $pct", pct in 1..99)

        val all11 = fullMap.segments(line11).map { it.key }.toSet()
        assertEquals(100, fullMap.explorationPercentage(line11, all11))
        assertEquals(0, fullMap.explorationPercentage(line11, emptySet()))
    }

    @Test
    fun pass2026BillingRulesAndBusTransfers() {
        // Pure metro 45 rides at ¥6: regular = 90 + (270 - 90) * 0.9 = 252.0; 45-pass = 210.0
        val data = MetroPersistedData(
            passInputMode = PassInputMode.MANUAL,
            manualFare = 6.0,
            monthlyRides = 45,
            busMode = BusTransferMode.NONE,
            overflowStrategy = OverflowStrategy.REGULAR
        )
        val reg = engine.regularBreakdown(data, 45, 6.0)
        assertEquals(252.0, reg.total, 0.01)

        val eval = engine.evaluate(data)
        assertEquals(MetroPassTier.P45, eval.bestPlan.tier)
        assertEquals(210.0, eval.bestPlan.total, 0.01)
        assertEquals(42.0, eval.savingsVsRegular, 0.01)

        // Verify chronological ride summary with bus before & after
        var rideData = MetroPersistedData(
            purchasedPass = PurchasedMetroPass(isRegistered = true, totalRides = 45, price = 210.0)
        )
        rideData = engine.addRideRecord(
            data = rideData,
            originName = "人民广场",
            destName = "张江高科",
            singleFare = 6,
            hasBusBefore = true,
            hasBusAfter = true,
            busFare = 2.0
        )
        val summary = engine.purchasedPassSummary(rideData)
        // passBusCashCost = 4.0 (2+2, no discount), normalMetro = 5.0 (6-1), normalBus = 3.0 (2 + (2-1))
        assertEquals(4.0, summary.passBusCashCost, 0.001)
        assertEquals(214.0, summary.passTotalWithBus, 0.001)
        assertEquals(5.0, summary.normalMetroTotal, 0.001)
        assertEquals(3.0, summary.normalBusTotal, 0.001)
    }

    @Test
    fun activeOnlyFleetDatabaseAndCarriageLookup() {
        assertEquals(57, MetroFleetDatabase.allSeries.size)
        assertEquals(1315, MetroFleetDatabase.totalTrainCount)

        // No retired models or railfan nicknames
        assertNull(MetroFleetDatabase.series("01A01"))
        assertNull(MetroFleetDatabase.series("CRH2A"))
        assertFalse(MetroFleetDatabase.allSeries.any { it.features.contains("老老八") || it.modelCode.contains("老老八") })

        val hit1152 = MetroFleetDatabase.lookup("1152")
        assertNotNull(hit1152)
        assertEquals("11A01", hit1152!!.series.modelCode)

        val carHit = MetroFleetDatabase.lookup("110521")
        assertNotNull(carHit)
        assertEquals("1152", carHit!!.trainNumber)
        assertEquals("11A01", carHit.series.modelCode)
        assertEquals("110521", carHit.matchedCarriageNumber)

        val airportCarHit = MetroFleetDatabase.lookup("JC40011")
        assertNotNull(airportCarHit)
        assertEquals("JC4001", airportCarHit!!.trainNumber)
        assertEquals("JC4001", airportCarHit.headAssetName)

        // Verify train head icon mappings and physical asset existence
        assertEquals("11A01", hit1152.headAssetName)
        assertEquals("03A02_04A02", MetroFleetDatabase.series("03A02")!!.headAssetName)
        assertEquals("03A02_04A02", MetroFleetDatabase.series("04A02")!!.headAssetName)
        assertEquals("T01", MetroFleetDatabase.series("APM300")!!.headAssetName)
        assertEquals("SMT", MetroFleetDatabase.series("TR-08")!!.headAssetName)
        assertEquals("JC4001", MetroFleetDatabase.series("NH-C")!!.headAssetName)
        assertEquals("0952", MetroFleetDatabase.lookup("0952")!!.headAssetName)
        assertEquals("09A03", MetroFleetDatabase.lookup("0953")!!.headAssetName)
        assertEquals("SMTC", MetroFleetDatabase.trainHeadAssetName(null, null, "SMTC"))
        assertEquals("CRH6A", MetroFleetDatabase.series("CRH6A")!!.headAssetName)

        val headDir = listOf(File("src/main/assets/train_heads"), File("app/src/main/assets/train_heads")).first { it.exists() }
        for (series in MetroFleetDatabase.allSeries) {
            val asset = series.headAssetName
            assertNotNull("Every active series should map to a train head PNG, missing for ${series.id}", asset)
            assertTrue("Missing head asset PNG: $asset.png for ${series.id}", File(headDir, "$asset.png").exists())
        }
    }

    @Test
    fun crossPlatformBackupJsonRoundTrip() {
        var data = MetroPersistedData(
            purchasedPass = PurchasedMetroPass(isRegistered = true, totalRides = 45, price = 210.0)
        )
        data = engine.addRideRecord(data, "嘉定北", "南京东路", 7, true, false, 2.0, actualLineNames = listOf("11号线", "2号线"))
        val (encoded, summary) = engine.encodeBackup(data)
        assertEquals(1, summary.rideLogCount)
        assertTrue(encoded.contains("\"formatVersion\": 1"))

        val decoded = engine.decodeBackup(encoded).getOrThrow()
        assertEquals(1, decoded.second.rideLogCount)
        assertEquals("嘉定北", decoded.first.data.rideLogs.first().originName)
        assertEquals(listOf("11号线", "2号线"), decoded.first.data.rideLogs.first().actualLineNames)

        // Verify lenient migration when importing an older iOS backup with legacy designStyle ("apple")
        val legacyIosJson = encoded.replace("\"dispatchPanel\"", "\"apple\"")
        val migrated = engine.decodeBackup(legacyIosJson).getOrThrow()
        assertEquals(
            com.shmetro.toolbox.data.AppDesignStyle.DISPATCH_PANEL,
            migrated.first.data.preferences.designStyle
        )
    }
}
