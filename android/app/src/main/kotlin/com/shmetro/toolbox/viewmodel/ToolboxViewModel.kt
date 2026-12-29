package com.shmetro.toolbox.viewmodel

import android.app.Application
import android.net.Uri
import androidx.lifecycle.AndroidViewModel
import com.shmetro.toolbox.data.AppColorSchemeMode
import com.shmetro.toolbox.data.AppPreferences
import com.shmetro.toolbox.data.ArchivedMetroPass
import com.shmetro.toolbox.data.BusTransferMode
import com.shmetro.toolbox.data.CommuteEngine
import com.shmetro.toolbox.data.CommuteEvaluationSummary
import com.shmetro.toolbox.data.MetroBackup
import com.shmetro.toolbox.data.MetroBackupSummary
import com.shmetro.toolbox.data.MetroCompactNetwork
import com.shmetro.toolbox.data.MetroFleetDatabase
import com.shmetro.toolbox.data.MetroFootprintSummary
import com.shmetro.toolbox.data.MetroFullMapNetwork
import com.shmetro.toolbox.data.MetroPersistedData
import com.shmetro.toolbox.data.MetroRouteResult
import com.shmetro.toolbox.data.MonthlyPassSnapshot
import com.shmetro.toolbox.data.OverflowStrategy
import com.shmetro.toolbox.data.PassInputMode
import com.shmetro.toolbox.data.PassRideRecord
import com.shmetro.toolbox.data.PriceHikeComparison
import com.shmetro.toolbox.data.PurchasedMetroPass
import com.shmetro.toolbox.data.PurchasedPassUsageSummary
import com.shmetro.toolbox.data.RecentFareQuery
import com.shmetro.toolbox.data.RelayAccentPalette
import com.shmetro.toolbox.data.RelayGridStyle
import com.shmetro.toolbox.data.SavedCommuteProfile
import com.shmetro.toolbox.data.TrainCheckInRecord
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.serialization.encodeToString
import java.io.File
import java.time.Instant
import java.time.ZoneId
import java.util.Locale

class ToolboxViewModel(application: Application) : AndroidViewModel(application) {
    val network: MetroCompactNetwork
    val fullMap: MetroFullMapNetwork
    val engine: CommuteEngine
    val fleet = MetroFleetDatabase

    private val storageFile: File

    private val _state = MutableStateFlow(MetroPersistedData())
    val state: StateFlow<MetroPersistedData> = _state.asStateFlow()

    private val _storageFileSizeBytes = MutableStateFlow<Int?>(null)
    val storageFileSizeBytes: StateFlow<Int?> = _storageFileSizeBytes.asStateFlow()

    private val _loadError = MutableStateFlow<String?>(null)
    val loadError: StateFlow<String?> = _loadError.asStateFlow()

    init {
        val compactJson = application.assets.open("shmetro_compact.json").bufferedReader(Charsets.UTF_8).use { it.readText() }
        val fullJson = application.assets.open("shmetro_full_map.json").bufferedReader(Charsets.UTF_8).use { it.readText() }
        network = MetroCompactNetwork(compactJson)
        fullMap = MetroFullMapNetwork(fullJson)
        engine = CommuteEngine(network, fullMap)

        val dir = File(application.filesDir, "ShanghaiMetroFare")
        if (!dir.exists()) dir.mkdirs()
        storageFile = File(dir, "commute_data.json")
        reloadFromDisk()
    }

    val current: MetroPersistedData get() = _state.value

    // MARK: - Derived Computations

    fun calcRoute(): MetroRouteResult? = engine.calcRoute(current)
    fun calcEffectiveFare(): Int = engine.calcEffectiveFare(current)
    fun passRoute(): MetroRouteResult? = engine.passRoute(current)
    fun passEffectiveFare(): Double = engine.passEffectiveFare(current)
    fun evaluate(rides: Int = current.monthlyRides, fare: Double = passEffectiveFare()): CommuteEvaluationSummary =
        engine.evaluate(current, rides, fare)
    fun priceHikeComparison(): PriceHikeComparison? = engine.priceHikeComparison(current)
    fun purchasedPassSummary(): PurchasedPassUsageSummary = engine.purchasedPassSummary(current)
    fun footprintSummary(): MetroFootprintSummary = engine.footprintSummary(current.checkedInSegments.toSet())
    fun currentPassFootprint(): Pair<List<String>, List<String>> = engine.footprintFromRides(current.rideLogs)

    // MARK: - Preferences

    fun updatePreferences(transform: (AppPreferences) -> AppPreferences) {
        commit { it.copy(preferences = transform(it.preferences)) }
    }

    fun setPalette(palette: RelayAccentPalette) = updatePreferences { it.copy(relayPalette = palette) }
    fun setGridStyle(style: RelayGridStyle) = updatePreferences { it.copy(gridStyle = style) }
    fun setColorScheme(mode: AppColorSchemeMode) = updatePreferences { it.copy(colorScheme = mode) }

    // MARK: - Quick Fare Calculator

    fun setCalcOrigin(stationName: String) {
        commit { it.copy(calcOriginName = stationName) }
        recordRecentQuery(stationName, current.calcDestName, current.calcFareOffset)
    }

    fun setCalcDest(stationName: String) {
        commit { it.copy(calcDestName = stationName) }
        recordRecentQuery(current.calcOriginName, stationName, current.calcFareOffset)
    }

    fun setCalcRoute(originName: String, destName: String, fareOffset: Int = 0) {
        commit {
            it.copy(
                calcOriginName = originName,
                calcDestName = destName,
                calcFareOffset = fareOffset.coerceIn(-5, 5)
            )
        }
        recordRecentQuery(originName, destName, fareOffset)
    }

    fun swapCalcStations() {
        commit { it.copy(calcOriginName = it.calcDestName, calcDestName = it.calcOriginName) }
    }

    fun adjustCalcFareOffset(delta: Int) {
        commit { it.copy(calcFareOffset = (it.calcFareOffset + delta).coerceIn(-5, 5)) }
    }

    fun resetCalcFareOffset() {
        commit { it.copy(calcFareOffset = 0) }
    }

    fun applyCalcRouteToPassPlanner() {
        commit {
            it.copy(
                passInputMode = PassInputMode.STATION,
                passOriginName = it.calcOriginName,
                passDestName = it.calcDestName,
                passFareOffset = it.calcFareOffset
            )
        }
    }

    private fun recordRecentQuery(originName: String, destName: String, fareOffset: Int) {
        if (originName == destName) return
        val entry = RecentFareQuery(originName = originName, destName = destName, fareOffset = fareOffset)
        commit { d ->
            val next = (listOf(entry) + d.recentQueries.filterNot { it.routeKey == entry.routeKey }).take(20)
            d.copy(recentQueries = next)
        }
    }

    fun clearRecentQueries() {
        commit { it.copy(recentQueries = emptyList()) }
    }

    // MARK: - Pass Planner Settings & Saved Profiles / Snapshots

    fun setPassInputMode(mode: PassInputMode) = commit { it.copy(passInputMode = mode) }
    fun setPassOrigin(name: String) = commit { it.copy(passOriginName = name) }
    fun setPassDest(name: String) = commit { it.copy(passDestName = name) }
    fun swapPassStations() = commit { it.copy(passOriginName = it.passDestName, passDestName = it.passOriginName) }
    fun adjustPassFareOffset(delta: Int) = commit { it.copy(passFareOffset = (it.passFareOffset + delta).coerceIn(-5, 5)) }
    fun setManualFare(fare: Double) = commit { it.copy(manualFare = fare.coerceIn(3.0, 20.0)) }
    fun setMonthlyRides(rides: Int) = commit { it.copy(monthlyRides = rides.coerceIn(1, 150)) }
    fun setOverflowStrategy(strategy: OverflowStrategy) = commit { it.copy(overflowStrategy = strategy) }
    fun setBusMode(mode: BusTransferMode) = commit { it.copy(busMode = mode) }
    fun setBusPerTrip(value: Double) = commit { it.copy(busPerTrip = value.coerceIn(0.0, 2.0)) }
    fun setBusMonthlyCount(count: Int) = commit { it.copy(busMonthlyCount = count.coerceIn(0, 200)) }
    fun setBusFare(fare: Double) = commit { it.copy(busFare = fare.coerceIn(1.0, 4.0)) }

    fun saveCurrentProfile(rawName: String): SavedCommuteProfile {
        val d = current
        val resolvedName = rawName.trim().ifEmpty { engine.passRouteTitle(d) }
        val profile = SavedCommuteProfile(
            name = resolvedName,
            passInputMode = d.passInputMode,
            passOriginName = d.passOriginName,
            passDestName = d.passDestName,
            passFareOffset = d.passFareOffset,
            manualFare = d.manualFare,
            monthlyRides = d.monthlyRides,
            overflowStrategy = d.overflowStrategy,
            busMode = d.busMode,
            busPerTrip = d.busPerTrip,
            busMonthlyCount = d.busMonthlyCount,
            busFare = d.busFare
        )
        commit {
            val next = (listOf(profile) + it.savedProfiles.filterNot { p -> p.name == resolvedName }).take(24)
            it.copy(savedProfiles = next)
        }
        return profile
    }

    fun applyProfile(profile: SavedCommuteProfile) {
        commit {
            it.copy(
                passInputMode = profile.passInputMode,
                passOriginName = profile.passOriginName,
                passDestName = profile.passDestName,
                passFareOffset = profile.passFareOffset.coerceIn(-5, 5),
                manualFare = profile.manualFare.coerceIn(3.0, 20.0),
                monthlyRides = profile.monthlyRides.coerceIn(1, 150),
                overflowStrategy = profile.overflowStrategy,
                busMode = profile.busMode,
                busPerTrip = profile.busPerTrip,
                busMonthlyCount = profile.busMonthlyCount.coerceIn(0, 200),
                busFare = profile.busFare.coerceIn(1.0, 4.0)
            )
        }
    }

    fun deleteProfile(id: String) = commit { it.copy(savedProfiles = it.savedProfiles.filterNot { p -> p.id == id }) }

    fun recordCurrentPassSnapshot(note: String = ""): MonthlyPassSnapshot {
        val d = current
        val eval = engine.evaluate(d)
        val ld = Instant.now().atZone(ZoneId.systemDefault()).toLocalDate()
        val title = note.trim().ifEmpty { "${ld.year}年${ld.monthValue}月 通勤测算" }
        val snap = MonthlyPassSnapshot(
            title = title,
            routeSummary = engine.passRouteTitle(d),
            baseFare = engine.passEffectiveFare(d),
            monthlyRides = d.monthlyRides,
            busSummary = engine.busModeSummary(d),
            bestPlanTitle = eval.bestPlan.shortTitle,
            bestCost = eval.bestPlan.total,
            regularCost = eval.regularPlan.total,
            savings = eval.savingsVsRegular
        )
        commit { it.copy(passSnapshots = (listOf(snap) + it.passSnapshots).take(36)) }
        return snap
    }

    fun deletePassSnapshot(id: String) = commit { it.copy(passSnapshots = it.passSnapshots.filterNot { s -> s.id == id }) }

    // MARK: - Purchased Pass & Ride Logging

    fun updatePurchasedPass(
        totalRides: Int,
        price: Double,
        activationDateMillis: Long,
        validDays: Int = 30,
        resetRideLogs: Boolean = false,
        archivePreviousFirst: Boolean = false
    ) {
        commit { d ->
            var working = d
            if (archivePreviousFirst && working.purchasedPass.isRegistered) {
                working = engine.archiveCurrentPass(working, resetForNewPass = false).first
            }
            working.copy(
                purchasedPass = PurchasedMetroPass(
                    isRegistered = true,
                    totalRides = totalRides.coerceIn(1, 300),
                    price = price.coerceAtLeast(0.0),
                    activationDate = activationDateMillis,
                    validDays = validDays.coerceIn(1, 365)
                ),
                rideLogs = if (resetRideLogs) emptyList() else working.rideLogs,
                currentPassCheckedSegments = if (resetRideLogs) emptyList() else working.currentPassCheckedSegments
            )
        }
    }

    fun resetPurchasedPass() {
        commit {
            it.copy(
                purchasedPass = PurchasedMetroPass(),
                rideLogs = emptyList(),
                currentPassCheckedSegments = emptyList()
            )
        }
    }

    fun addRideRecord(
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
    ) {
        commit {
            engine.addRideRecord(
                data = it,
                originName = originName,
                destName = destName,
                singleFare = singleFare,
                hasBusBefore = hasBusBefore,
                hasBusAfter = hasBusAfter,
                busFare = busFare,
                dateMillis = dateMillis,
                roundTrip = roundTrip,
                actualLineNames = actualLineNames,
                viaStationNames = viaStationNames
            )
        }
    }

    fun quickRepeatRide(source: PassRideRecord, reverse: Boolean): PassRideRecord {
        val (updated, created) = engine.quickRepeatRide(current, source, reverse)
        commitDirect(updated)
        return created
    }

    fun updateRideRecord(updated: PassRideRecord) {
        commit { engine.updateRideRecord(it, updated) }
    }

    fun deleteRideRecord(id: String) {
        commit { it.copy(rideLogs = it.rideLogs.filterNot { r -> r.id == id }) }
    }

    fun clearRideLogs() {
        commit { it.copy(rideLogs = emptyList()) }
    }

    // MARK: - Archived Pass Keepsakes

    fun archiveCurrentPass(customTitle: String?, note: String, resetForNewPass: Boolean): ArchivedMetroPass? {
        val (updated, archived) = engine.archiveCurrentPass(current, customTitle, note, resetForNewPass)
        if (archived != null) commitDirect(updated)
        return archived
    }

    fun updateArchivedPass(id: String, title: String, note: String) {
        commit { d ->
            d.copy(
                archivedPasses = d.archivedPasses.map { p ->
                    if (p.id != id) p
                    else p.copy(
                        title = title.trim().ifEmpty { p.title },
                        note = note.trim()
                    )
                }
            )
        }
    }

    fun updateArchivedPassRide(passId: String, updatedRide: PassRideRecord) {
        commit { d ->
            val checked = d.checkedInSegments.toMutableSet()
            val updatedPasses = d.archivedPasses.map { p ->
                if (p.id != passId) p
                else {
                    val clean = updatedRide.copy(
                        actualLineNames = fullMap.orderLinesForTrip(
                            updatedRide.actualLineNames,
                            updatedRide.originName,
                            updatedRide.destName,
                            updatedRide.viaStationNames
                        )
                    )
                    val newLogs = p.rideLogs.map { if (it.id == clean.id) clean else it }
                    val (stations, lines) = engine.footprintFromRides(newLogs)
                    checked.addAll(engine.rideSegmentKeys(clean))
                    p.copy(
                        rideLogs = newLogs,
                        visitedStationNames = stations,
                        riddenLineNames = lines
                    )
                }
            }
            d.copy(archivedPasses = updatedPasses, checkedInSegments = checked.sorted())
        }
    }

    fun deleteArchivedPass(id: String) {
        commit { it.copy(archivedPasses = it.archivedPasses.filterNot { p -> p.id == id }) }
    }

    // MARK: - Full 24-Line Network Check-In

    fun toggleSegmentCheckIn(key: String) {
        if (!fullMap.segmentByKey.containsKey(key)) return
        commit { d ->
            val next = d.checkedInSegments.toMutableSet()
            if (!next.remove(key)) next.add(key)
            d.copy(checkedInSegments = next.sorted())
        }
    }

    fun toggleLineRangeCheckIn(lineID: Int, from: Int, to: Int): Pair<Boolean, Int> {
        val segs = fullMap.linePathSegments(lineID, from, to)
        if (segs.isEmpty()) return false to 0
        val keys = segs.map { it.key }
        val active = current.checkedInSegments.toSet()
        val shouldCheck = !keys.all { it in active }
        commit { d ->
            val next = d.checkedInSegments.toMutableSet()
            if (shouldCheck) next.addAll(keys) else next.removeAll(keys.toSet())
            d.copy(checkedInSegments = next.sorted())
        }
        return shouldCheck to keys.size
    }

    fun setEntireLineCheckIn(lineID: Int, checked: Boolean) {
        val keys = fullMap.segments(lineID).map { it.key }
        if (keys.isEmpty()) return
        commit { d ->
            val next = d.checkedInSegments.toMutableSet()
            if (checked) next.addAll(keys) else next.removeAll(keys.toSet())
            d.copy(checkedInSegments = next.sorted())
        }
    }

    fun clearAllMapCheckIns() {
        commit { it.copy(checkedInSegments = emptyList()) }
    }

    fun syncAllPassRidesToFullMap(): Int {
        val (updated, added) = engine.syncAllPassRidesToFullMap(current)
        if (added > 0) commitDirect(updated)
        return added
    }

    // MARK: - Rolling Stock / Train Number Check-Ins

    fun trainCheckIn(trainNumber: String): TrainCheckInRecord? {
        val clean = trainNumber.trim().uppercase(Locale.US)
        return current.trainCheckIns.firstOrNull { it.trainNumber.uppercase(Locale.US) == clean }
    }

    fun checkInTrain(number: String, modelCode: String, lineName: String): TrainCheckInRecord {
        val clean = number.trim().uppercase(Locale.US)
        trainCheckIn(clean)?.let { return it }
        val rec = TrainCheckInRecord(
            trainNumber = clean,
            modelCode = modelCode,
            lineName = lineName
        )
        commit { d ->
            d.copy(trainCheckIns = engine.sortTrainCheckIns(d.trainCheckIns + rec))
        }
        return rec
    }

    fun removeTrainCheckIn(trainNumber: String) {
        val clean = trainNumber.trim().uppercase(Locale.US)
        commit { d ->
            d.copy(trainCheckIns = d.trainCheckIns.filterNot { it.trainNumber.uppercase(Locale.US) == clean })
        }
    }

    // MARK: - Offline Single-File Backup & Restore (SAF Uri)

    fun exportBackupToUri(uri: Uri): Result<MetroBackupSummary> = runCatching {
        val (encoded, summary) = engine.encodeBackup(current)
        val out = getApplication<Application>().contentResolver.openOutputStream(uri, "wt")
            ?: error("无法写入所选备份位置。")
        out.use { it.write(encoded.toByteArray(Charsets.UTF_8)) }
        summary
    }

    fun inspectBackupFromUri(uri: Uri): Result<Pair<MetroBackup, MetroBackupSummary>> = runCatching {
        val input = getApplication<Application>().contentResolver.openInputStream(uri)
            ?: error("无法读取所选备份文件。")
        val bytes = input.use { it.readBytes() }
        if (bytes.size > MetroBackup.MAX_BYTES) error("备份文件超过 10 MB，无法导入。")
        engine.decodeBackup(bytes.toString(Charsets.UTF_8)).getOrThrow()
    }

    fun restoreBackup(backup: MetroBackup) {
        val normalized = engine.normalizeLoadedData(backup.data)
        _loadError.value = null
        commitDirect(normalized, ignoreLoadError = true)
    }

    // MARK: - Local Atomic JSON Persistence

    fun reloadFromDisk() {
        if (!storageFile.exists()) {
            _loadError.value = null
            commitDirect(current, ignoreLoadError = true)
            return
        }
        runCatching {
            val raw = storageFile.readText(Charsets.UTF_8)
            val decoded = engine.json.decodeFromString<MetroPersistedData>(raw)
            val normalized = engine.normalizeLoadedData(decoded)
            _state.value = normalized
            _storageFileSizeBytes.value = raw.toByteArray(Charsets.UTF_8).size
            _loadError.value = null
        }.onFailure {
            _loadError.value = "本机存储文件暂时无法读取，请尝试从备份恢复。"
        }
    }

    private fun commit(transform: (MetroPersistedData) -> MetroPersistedData) {
        commitDirect(transform(_state.value))
    }

    private fun commitDirect(next: MetroPersistedData, ignoreLoadError: Boolean = false) {
        val now = System.currentTimeMillis()
        val withTs = next.copy(lastSavedAt = now)
        _state.value = withTs
        if (!ignoreLoadError && _loadError.value != null) return
        runCatching {
            val encoded = engine.json.encodeToString(withTs)
            val tmp = File(storageFile.parentFile, "${storageFile.name}.tmp")
            tmp.writeText(encoded, Charsets.UTF_8)
            if (!tmp.renameTo(storageFile)) {
                storageFile.writeText(encoded, Charsets.UTF_8)
                tmp.delete()
            }
            _storageFileSizeBytes.value = encoded.toByteArray(Charsets.UTF_8).size
        }
    }
}
