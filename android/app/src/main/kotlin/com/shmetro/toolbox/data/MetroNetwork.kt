package com.shmetro.toolbox.data

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.double
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.util.PriorityQueue
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

// MARK: - Compact 19-Line Pass-Eligible Metro Network (415 Stations)

data class MetroLineInfo(
    val id: Int,
    val name: String,
    val shortName: String,
    val hexColor: String,
    val stationIDs: List<Int>
) {
    val colorArgb: Long get() = parseMetroHexColor(hexColor)
    val usesDarkForeground: Boolean
        get() = hexColor.uppercase() in setOf("#FCD600", "#DAC17D", "#98D1C0")
}

data class MetroStation(
    val id: Int,
    val name: String,
    val fullPinyin: String,
    val initials: String,
    val lineIDs: List<Int>
)

data class MetroRouteSegment(
    val id: Int,
    val lineID: Int,
    val fromStationID: Int,
    val toStationID: Int,
    val stops: Int
)

data class MetroRouteResult(
    val originID: Int,
    val destinationID: Int,
    val distanceKm: Double,
    val stops: Int,
    val segments: List<MetroRouteSegment>,
    val fare2026: Int,
    val fareOld: Int
) {
    val transferCount: Int get() = max(0, segments.size - 1)
}

data class MetroTrackSegment(
    val key: String,
    val lineID: Int,
    val fromID: Int,
    val toID: Int,
    val distanceKm: Double
)

data class MetroLineTrackSection(
    val id: String,
    val title: String,
    val isBranch: Boolean,
    val isLoop: Boolean,
    val stationIDs: List<Int>,
    val segments: List<MetroTrackSegment>
)

class MetroCompactNetwork(jsonText: String) {
    data class Edge(val to: Int, val distanceKm: Double, val lineID: Int)

    val lines: List<MetroLineInfo>
    val stations: List<MetroStation>
    val allSegments: List<MetroTrackSegment>
    val segmentByKey: Map<String, MetroTrackSegment>
    val segmentsByLine: Map<Int, List<MetroTrackSegment>>
    val totalNetworkDistanceKm: Double

    private val adjacency: Array<MutableList<Edge>>
    private val nameIndex: Map<String, Int>
    private val lineNameIndex: Map<String, Int>

    init {
        val root = Json.parseToJsonElement(jsonText).jsonObject
        val rawLines = root["lines"]?.jsonArray ?: JsonArray(emptyList())
        val rawStations = root["stations"]?.jsonArray ?: JsonArray(emptyList())
        val rawEdges = root["edges"]?.jsonArray ?: JsonArray(emptyList())

        val builtLines = rawLines.mapIndexed { idx, el ->
            val arr = el.jsonArray
            val name = arr[0].jsonPrimitive.content
            val color = arr[1].jsonPrimitive.content
            val stIds = arr[2].jsonArray.map { it.jsonPrimitive.int }
            MetroLineInfo(
                id = idx,
                name = name,
                shortName = name.replace("号线", ""),
                hexColor = color,
                stationIDs = stIds
            )
        }
        lines = builtLines

        val builtStations = rawStations.mapIndexed { idx, el ->
            val arr = el.jsonArray
            MetroStation(
                id = idx,
                name = arr[0].jsonPrimitive.content,
                fullPinyin = arr[1].jsonPrimitive.content,
                initials = arr[2].jsonPrimitive.content,
                lineIDs = arr[3].jsonArray.map { it.jsonPrimitive.int }
            )
        }
        stations = builtStations

        nameIndex = builtStations.associate { it.name to it.id }
        lineNameIndex = builtLines.associate { it.name to it.id }

        val adj = Array(builtStations.size) { mutableListOf<Edge>() }
        val builtSegments = mutableListOf<MetroTrackSegment>()
        val segMap = HashMap<String, MetroTrackSegment>()
        val segsByLine = HashMap<Int, MutableList<MetroTrackSegment>>()
        var totalKm = 0.0

        for (el in rawEdges) {
            val arr = el.jsonArray
            val u = arr[0].jsonPrimitive.int
            val v = arr[1].jsonPrimitive.int
            val dist = arr[2].jsonPrimitive.double
            val lineID = arr[3].jsonPrimitive.int
            if (u in adj.indices && v in adj.indices) {
                adj[u].add(Edge(v, dist, lineID))
                adj[v].add(Edge(u, dist, lineID))

                val lineName = builtLines.getOrNull(lineID)?.name ?: "L$lineID"
                val key = canonicalSegmentKey(lineName, builtStations[u].name, builtStations[v].name)
                if (!segMap.containsKey(key)) {
                    val seg = MetroTrackSegment(key, lineID, u, v, dist)
                    builtSegments.add(seg)
                    segMap[key] = seg
                    segsByLine.getOrPut(lineID) { mutableListOf() }.add(seg)
                    totalKm += dist
                }
            }
        }
        adjacency = adj
        allSegments = builtSegments
        segmentByKey = segMap
        segmentsByLine = segsByLine
        totalNetworkDistanceKm = totalKm
    }

    fun stationID(named: String): Int? = nameIndex[named]
    fun station(id: Int): MetroStation? = stations.getOrNull(id)
    fun line(id: Int): MetroLineInfo? = lines.getOrNull(id)
    fun lineID(named: String): Int? = lineNameIndex[named]

    fun searchStations(query: String, lineID: Int?): List<MetroStation> {
        val q = query.trim().lowercase().replace(" ", "")
        val pool: List<Int> = if (lineID != null) {
            line(lineID)?.stationIDs ?: emptyList()
        } else {
            stations.indices.toList()
        }
        if (q.isEmpty()) {
            return if (lineID != null) {
                pool.mapNotNull { station(it) }
            } else {
                stations.sortedWith(compareByDescending<MetroStation> { it.lineIDs.size }.thenBy { it.id })
            }
        }
        val scored = ArrayList<Pair<MetroStation, Int>>(64)
        for (idx in pool) {
            val st = station(idx) ?: continue
            val nameLow = st.name.lowercase()
            val lineMatch = st.lineIDs.any { lid -> line(lid)?.name?.lowercase()?.contains(q) == true }
            val score: Int? = when {
                nameLow == q -> -20
                nameLow.startsWith(q) -> 0
                st.initials == q -> 1
                st.initials.startsWith(q) -> 2
                st.fullPinyin.startsWith(q) -> 3
                nameLow.contains(q) -> 4
                st.initials.contains(q) -> 5
                st.fullPinyin.contains(q) -> 6
                lineMatch -> 7
                else -> null
            }
            if (score != null) scored.add(st to score)
        }
        scored.sortWith(
            compareBy<Pair<MetroStation, Int>> { it.second }
                .thenByDescending { it.first.lineIDs.size }
                .thenBy { it.first.id }
        )
        return scored.map { it.first }
    }

    fun shortestRoute(from: Int, to: Int): MetroRouteResult? {
        val count = stations.size
        if (from !in 0 until count || to !in 0 until count) return null
        if (from == to) {
            return MetroRouteResult(from, to, 0.0, 0, emptyList(), 3, 3)
        }

        val dist = DoubleArray(count) { Double.POSITIVE_INFINITY }
        val prevNode = IntArray(count) { -1 }
        val prevLine = IntArray(count) { -1 }
        val visited = BooleanArray(count)

        data class HeapNode(val dist: Double, val node: Int, val lineID: Int)
        val pq = PriorityQueue<HeapNode>(compareBy { it.dist })
        dist[from] = 0.0
        pq.add(HeapNode(0.0, from, -1))

        while (pq.isNotEmpty()) {
            val (d, u, curLine) = pq.poll()!!
            if (visited[u]) continue
            visited[u] = true
            if (u == to) break

            for (e in adjacency[u]) {
                if (visited[e.to]) continue
                val tie = if (curLine != -1 && curLine != e.lineID) 0.001 else 0.0
                val nd = d + e.distanceKm + tie
                if (nd < dist[e.to]) {
                    dist[e.to] = nd
                    prevNode[e.to] = u
                    prevLine[e.to] = e.lineID
                    pq.add(HeapNode(nd, e.to, e.lineID))
                }
            }
        }

        if (!dist[to].isFinite()) return null

        val pathNodes = ArrayList<Int>()
        val pathLines = ArrayList<Int>()
        var cur = to
        while (cur != -1) {
            pathNodes.add(cur)
            if (prevNode[cur] != -1) pathLines.add(prevLine[cur])
            cur = prevNode[cur]
        }
        pathNodes.reverse()
        pathLines.reverse()

        var exactDist = 0.0
        for (i in pathLines.indices) {
            val u = pathNodes[i]
            val v = pathNodes[i + 1]
            val lid = pathLines[i]
            val edge = adjacency[u].firstOrNull { it.to == v && it.lineID == lid }
                ?: adjacency[u].firstOrNull { it.to == v }
            if (edge != null) exactDist += edge.distanceKm
        }

        val segments = ArrayList<MetroRouteSegment>()
        for (i in pathLines.indices) {
            val lid = pathLines[i]
            val fromID = pathNodes[i]
            val toID = pathNodes[i + 1]
            val last = segments.lastOrNull()
            if (last != null && last.lineID == lid) {
                segments[segments.lastIndex] = last.copy(toStationID = toID, stops = last.stops + 1)
            } else {
                segments.add(MetroRouteSegment(segments.size, lid, fromID, toID, 1))
            }
        }

        return MetroRouteResult(
            originID = from,
            destinationID = to,
            distanceKm = exactDist,
            stops = pathLines.size,
            segments = segments,
            fare2026 = fare2026(exactDist),
            fareOld = fareOld(exactDist)
        )
    }

    companion object {
        val POPULAR_ROUTES: List<Pair<String, String>> = listOf(
            "人民广场" to "张江高科",
            "莘庄" to "人民广场",
            "陆家嘴" to "张江高科",
            "虹桥火车站" to "陆家嘴",
            "松江新城" to "漕河泾开发区",
            "嘉定北" to "静安寺",
            "滴水湖" to "龙阳路"
        )

        fun canonicalSegmentKey(lineName: String, stationA: String, stationB: String): String =
            if (stationA <= stationB) "$lineName|$stationA|$stationB" else "$lineName|$stationB|$stationA"

        fun fare2026(distanceKm: Double): Int = when {
            distanceKm <= 4.0 -> 3
            distanceKm <= 8.0 -> 4
            distanceKm <= 12.0 -> 5
            distanceKm <= 16.0 -> 6
            distanceKm <= 23.0 -> 7
            distanceKm <= 30.0 -> 8
            distanceKm <= 40.0 -> 9
            distanceKm <= 50.0 -> 10
            else -> 10 + ceil((distanceKm - 50.0) / 15.0).toInt()
        }

        fun fareOld(distanceKm: Double): Int = when {
            distanceKm <= 6.0 -> 3
            else -> 3 + ceil((distanceKm - 6.0) / 10.0).toInt()
        }
    }
}

// MARK: - Full 24-Line Shanghai Rail Transit Network (435 Stations, 530 Segments)

enum class RailLineKind(val raw: String, val badgeText: String?) {
    METRO("metro", null),
    CHONGMING("chongming", "崇明线"),
    MAGLEV("maglev", "磁浮"),
    SUBURBAN("suburban", "市域铁"),
    RAILWAY("railway", "金山铁路");

    val isPassEligible: Boolean get() = this == METRO

    companion object {
        fun fromRaw(raw: String): RailLineKind = entries.firstOrNull { it.raw == raw } ?: METRO
    }
}

data class FullMapLineInfo(
    val id: Int,
    val name: String,
    val shortName: String,
    val hexColor: String,
    val kind: RailLineKind,
    val stationIDs: List<Int>
) {
    val colorArgb: Long get() = parseMetroHexColor(hexColor)
    val usesDarkForeground: Boolean
        get() = hexColor.uppercase() in setOf("#FCD600", "#DAC17D", "#98D1C0")
}

data class FullMapStation(
    val id: Int,
    val name: String,
    val fullPinyin: String,
    val initials: String,
    val lineIDs: List<Int>,
    val x: Double,
    val y: Double
) {
    val isTransfer: Boolean get() = lineIDs.size > 1
}

class MetroFullMapNetwork(jsonText: String) {
    val lines: List<FullMapLineInfo>
    val stations: List<FullMapStation>
    val allSegments: List<MetroTrackSegment>
    val segmentByKey: Map<String, MetroTrackSegment>
    val segmentsByLine: Map<Int, List<MetroTrackSegment>>
    val sectionsByLine: Map<Int, List<MetroLineTrackSection>>
    val totalNetworkDistanceKm: Double

    private val nameIndex: Map<String, Int>
    private val lineNameIndex: Map<String, Int>

    init {
        val root = Json.parseToJsonElement(jsonText).jsonObject
        val rawLines = root["lines"]?.jsonArray ?: JsonArray(emptyList())
        val rawStations = root["stations"]?.jsonArray ?: JsonArray(emptyList())
        val rawEdges = root["edges"]?.jsonArray ?: JsonArray(emptyList())

        val builtLines = rawLines.mapIndexed { idx, el ->
            val arr = el.jsonArray
            val name = arr[0].jsonPrimitive.content
            val color = arr[1].jsonPrimitive.content
            val kind = RailLineKind.fromRaw(arr[2].jsonPrimitive.content)
            val stIds = arr[3].jsonArray.map { it.jsonPrimitive.int }
            val shortName = when (name) {
                "机场联络线" -> "机场线"
                "金山铁路" -> "金山"
                "磁浮线" -> "磁浮"
                "南汇线" -> "南汇"
                "浦江线" -> "浦江"
                else -> name.replace("号线", "")
            }
            FullMapLineInfo(idx, name, shortName, color, kind, stIds)
        }
        lines = builtLines

        val builtStations = rawStations.mapIndexed { idx, el ->
            val arr = el.jsonArray
            FullMapStation(
                id = idx,
                name = arr[0].jsonPrimitive.content,
                fullPinyin = arr[1].jsonPrimitive.content,
                initials = arr[2].jsonPrimitive.content,
                lineIDs = arr[3].jsonArray.map { it.jsonPrimitive.int },
                x = arr[4].jsonPrimitive.double,
                y = arr[5].jsonPrimitive.double
            )
        }
        stations = builtStations

        nameIndex = builtStations.associate { it.name to it.id }
        lineNameIndex = builtLines.associate { it.name to it.id }

        val builtSegments = mutableListOf<MetroTrackSegment>()
        val segMap = HashMap<String, MetroTrackSegment>()
        val segsByLine = HashMap<Int, MutableList<MetroTrackSegment>>()
        var totalKm = 0.0

        for (el in rawEdges) {
            val arr = el.jsonArray
            val u = arr[0].jsonPrimitive.int
            val v = arr[1].jsonPrimitive.int
            val dist = arr[2].jsonPrimitive.double
            val lineID = arr[3].jsonPrimitive.int
            if (u in builtStations.indices && v in builtStations.indices) {
                val lineName = builtLines.getOrNull(lineID)?.name ?: "L$lineID"
                val key = MetroCompactNetwork.canonicalSegmentKey(lineName, builtStations[u].name, builtStations[v].name)
                if (!segMap.containsKey(key)) {
                    val seg = MetroTrackSegment(key, lineID, u, v, dist)
                    builtSegments.add(seg)
                    segMap[key] = seg
                    segsByLine.getOrPut(lineID) { mutableListOf() }.add(seg)
                    totalKm += dist
                }
            }
        }
        allSegments = builtSegments
        segmentByKey = segMap
        segmentsByLine = segsByLine
        totalNetworkDistanceKm = totalKm

        val builtSections = HashMap<Int, List<MetroLineTrackSection>>()
        for (line in builtLines) {
            builtSections[line.id] = buildTrackSections(line, segsByLine[line.id].orEmpty(), builtStations)
        }
        sectionsByLine = builtSections
    }

    fun station(id: Int): FullMapStation? = stations.getOrNull(id)
    fun stationID(named: String): Int? = nameIndex[named]
    fun line(id: Int): FullMapLineInfo? = lines.getOrNull(id)
    fun lineID(named: String): Int? = lineNameIndex[named]
    fun segments(lineID: Int): List<MetroTrackSegment> = segmentsByLine[lineID].orEmpty()
    fun sections(lineID: Int): List<MetroLineTrackSection> = sectionsByLine[lineID].orEmpty()

    fun explorationPercentage(lineID: Int, checked: Set<String>): Int {
        val segs = segments(lineID)
        if (segs.isEmpty()) return 0
        val lit = segs.count { checked.contains(it.key) }
        if (lit <= 0) return 0
        if (lit >= segs.size) return 100
        return ((lit.toDouble() / segs.size.toDouble()) * 100.0).roundToInt().coerceIn(1, 99)
    }

    fun linePathSegments(lineID: Int, from: Int, to: Int): List<MetroTrackSegment> {
        if (from == to) return emptyList()
        val lineSegs = segments(lineID)
        if (lineSegs.isEmpty()) return emptyList()

        val adj = HashMap<Int, MutableList<Pair<Int, MetroTrackSegment>>>()
        for (seg in lineSegs) {
            adj.getOrPut(seg.fromID) { mutableListOf() }.add(seg.toID to seg)
            adj.getOrPut(seg.toID) { mutableListOf() }.add(seg.fromID to seg)
        }
        if (!adj.containsKey(from) || !adj.containsKey(to)) return emptyList()

        val visited = HashSet<Int>()
        val prevNode = HashMap<Int, Int>()
        val prevSeg = HashMap<Int, MetroTrackSegment>()
        val queue = ArrayDeque<Int>()
        visited.add(from)
        queue.add(from)
        var found = false

        while (queue.isNotEmpty()) {
            val u = queue.removeFirst()
            if (u == to) {
                found = true
                break
            }
            for ((next, seg) in adj[u].orEmpty()) {
                if (visited.add(next)) {
                    prevNode[next] = u
                    prevSeg[next] = seg
                    queue.add(next)
                }
            }
        }
        if (!found) return emptyList()

        val result = ArrayList<MetroTrackSegment>()
        var cur = to
        while (cur != from) {
            val seg = prevSeg[cur] ?: break
            val prev = prevNode[cur] ?: break
            result.add(seg)
            cur = prev
        }
        result.reverse()
        return result
    }

    /**
     * Automatically orders user-selected lines in natural travel order from origin to destination.
     * Example: 嘉定北 → 南京东路 with [2号线, 11号线] => [11号线, 2号线].
     */
    fun orderLinesForTrip(
        lineNames: List<String>,
        originName: String,
        destName: String,
        viaStationNames: List<String> = emptyList()
    ): List<String> {
        val unique = ArrayList<String>()
        for (n in lineNames) {
            if (n.isNotEmpty() && !unique.contains(n)) unique.add(n)
        }
        if (unique.size <= 1) return unique
        val originID = stationID(originName) ?: return unique
        val destID = stationID(destName) ?: return unique
        if (originID == destID) return unique
        val originStation = station(originID) ?: return unique
        val destStation = station(destID) ?: return unique

        val knownIDs = ArrayList<Int>()
        val unknownNames = ArrayList<String>()
        for (n in unique) {
            val lid = lineID(n)
            if (lid != null) knownIDs.add(lid) else unknownNames.add(n)
        }
        if (knownIDs.size <= 1) return unique

        val distFromOrigin = bfsHops(originID)
        val distToDest = bfsHops(destID)
        val originLineSet = originStation.lineIDs.toSet()
        val destLineSet = destStation.lineIDs.toSet()
        val viaIDs = viaStationNames.mapNotNull { stationID(it) }

        val stationSets = HashMap<Int, Set<Int>>()
        val dOrigin = HashMap<Int, Int>()
        val dDest = HashMap<Int, Int>()
        for (lid in knownIDs) {
            val stSet = line(lid)?.stationIDs?.toSet().orEmpty()
            stationSets[lid] = stSet
            dOrigin[lid] = stSet.minOfOrNull { distFromOrigin[it] } ?: 999
            dDest[lid] = stSet.minOfOrNull { distToDest[it] } ?: 999
        }

        fun sharesTransfer(a: Int, b: Int): Boolean {
            val sa = stationSets[a] ?: return false
            val sb = stationSets[b] ?: return false
            return sa.any { it in sb }
        }

        val anyServesOrigin = knownIDs.any { it in originLineSet }
        val anyServesDest = knownIDs.any { it in destLineSet }

        if (knownIDs.size <= 7) {
            data class PermScore(
                val endpointMiss: Int,
                val disconnected: Int,
                val chainMiss: Int,
                val chainKm: Double,
                val viaInversions: Int,
                val anchorHops: Int,
                val inversions: Int
            ) : Comparable<PermScore> {
                override fun compareTo(other: PermScore): Int {
                    if (endpointMiss != other.endpointMiss) return endpointMiss.compareTo(other.endpointMiss)
                    if (disconnected != other.disconnected) return disconnected.compareTo(other.disconnected)
                    if (chainMiss != other.chainMiss) return chainMiss.compareTo(other.chainMiss)
                    if (abs(chainKm - other.chainKm) > 1e-6) return chainKm.compareTo(other.chainKm)
                    if (viaInversions != other.viaInversions) return viaInversions.compareTo(other.viaInversions)
                    if (anchorHops != other.anchorHops) return anchorHops.compareTo(other.anchorHops)
                    return inversions.compareTo(other.inversions)
                }
            }

            var bestPerm = knownIDs.toList()
            var bestScore: PermScore? = null

            fun evaluate(perm: List<Int>) {
                val k = perm.size
                val oMiss = if (anyServesOrigin && perm[0] !in originLineSet) 1 else 0
                val dMiss = if (anyServesDest && perm[k - 1] !in destLineSet) 1 else 0
                val endpointMiss = oMiss + dMiss

                var disconnected = 0
                for (i in 0 until k - 1) {
                    if (!sharesTransfer(perm[i], perm[i + 1])) disconnected++
                }

                val stageSegs = if (perm[0] in originLineSet && perm[k - 1] in destLineSet) {
                    stagePathSegments(perm, originID, destID, viaIDs.toSet())
                } else null
                val chainMiss = if (stageSegs != null) 0 else 1
                val chainKm = stageSegs?.sumOf { it.distanceKm } ?: 1e9
                val anchorHops = (dOrigin[perm[0]] ?: 999) + (dDest[perm[k - 1]] ?: 999)

                var viaInversions = 0
                if (viaIDs.isNotEmpty()) {
                    val viaPos = viaIDs.mapNotNull { vid -> perm.indexOfFirst { stationSets[it]?.contains(vid) == true }.takeIf { it >= 0 } }
                    for (i in viaPos.indices) {
                        for (j in i + 1 until viaPos.size) {
                            if (viaPos[i] > viaPos[j]) viaInversions++
                        }
                    }
                }

                var inversions = 0
                for (i in 0 until k) {
                    val pi = (dOrigin[perm[i]] ?: 999) - (dDest[perm[i]] ?: 999)
                    for (j in i + 1 until k) {
                        val pj = (dOrigin[perm[j]] ?: 999) - (dDest[perm[j]] ?: 999)
                        if (pi > pj) inversions++
                    }
                }

                val score = PermScore(endpointMiss, disconnected, chainMiss, chainKm, viaInversions, anchorHops, inversions)
                val curBest = bestScore
                if (curBest == null || score < curBest) {
                    bestScore = score
                    bestPerm = perm.toList()
                }
            }

            val work = knownIDs.toMutableList()
            fun permute(idx: Int) {
                if (idx == work.size) {
                    evaluate(work)
                    return
                }
                for (i in idx until work.size) {
                    val tmp = work[idx]
                    work[idx] = work[i]
                    work[i] = tmp
                    permute(idx + 1)
                    work[i] = work[idx]
                    work[idx] = tmp
                }
            }
            permute(0)
            return bestPerm.mapNotNull { line(it)?.name } + unknownNames
        }

        val sortedIDs = knownIDs.sortedBy { lid ->
            val bias = when {
                lid in originLineSet -> -10_000
                lid in destLineSet -> 10_000
                else -> 0
            }
            bias + (dOrigin[lid] ?: 999) - (dDest[lid] ?: 999)
        }
        return sortedIDs.mapNotNull { line(it)?.name } + unknownNames
    }

    fun segmentsForRide(
        originName: String,
        destName: String,
        actualLineNames: List<String>,
        viaStationNames: List<String> = emptyList()
    ): List<MetroTrackSegment> {
        val originID = stationID(originName) ?: return emptyList()
        val destID = stationID(destName) ?: return emptyList()
        if (originID == destID) return emptyList()

        val orderedNames = orderLinesForTrip(actualLineNames, originName, destName, viaStationNames)
        val orderedLineIDs = orderedNames.mapNotNull { lineID(it) }
        val viaIDs = viaStationNames.mapNotNull { stationID(it) }.filter { it != originID && it != destID }

        if (viaIDs.isNotEmpty()) {
            val waypoints = listOf(originID) + viaIDs + listOf(destID)
            val prefSet = orderedLineIDs.toSet().takeIf { it.isNotEmpty() }
            val combined = ArrayList<MetroTrackSegment>()
            for (i in 0 until waypoints.size - 1) {
                combined.addAll(
                    weightedPathSegments(
                        from = waypoints[i],
                        to = waypoints[i + 1],
                        preferredLineIDs = prefSet,
                        preferPassEligibleOnly = prefSet == null
                    )
                )
            }
            return combined
        }

        if (orderedLineIDs.size == 1) {
            val single = linePathSegments(orderedLineIDs[0], originID, destID)
            if (single.isNotEmpty()) return single
        } else if (orderedLineIDs.size >= 2) {
            stagePathSegments(orderedLineIDs, originID, destID)?.let { return it }
        }

        return weightedPathSegments(
            from = originID,
            to = destID,
            preferredLineIDs = orderedLineIDs.toSet().takeIf { it.isNotEmpty() },
            preferPassEligibleOnly = orderedLineIDs.isEmpty()
        )
    }

    private fun bfsHops(startID: Int): IntArray {
        val adj = Array(stations.size) { mutableListOf<Int>() }
        for (seg in allSegments) {
            adj[seg.fromID].add(seg.toID)
            adj[seg.toID].add(seg.fromID)
        }
        val dist = IntArray(stations.size) { 999 }
        if (startID !in stations.indices) return dist
        dist[startID] = 0
        val q = ArrayDeque<Int>()
        q.add(startID)
        while (q.isNotEmpty()) {
            val u = q.removeFirst()
            val nd = dist[u] + 1
            for (v in adj[u]) {
                if (dist[v] > nd) {
                    dist[v] = nd
                    q.add(v)
                }
            }
        }
        return dist
    }

    private fun stagePathSegments(
        orderedLineIDs: List<Int>,
        originID: Int,
        destID: Int,
        preferredTransfers: Set<Int> = emptySet()
    ): List<MetroTrackSegment>? {
        val k = orderedLineIDs.size
        if (k < 1) return null

        val lineAdj = HashMap<Int, Map<Int, List<Pair<Int, MetroTrackSegment>>>>()
        val lineStationSets = HashMap<Int, Set<Int>>()
        for (lid in orderedLineIDs.toSet()) {
            val adj = HashMap<Int, MutableList<Pair<Int, MetroTrackSegment>>>()
            val stSet = HashSet<Int>()
            for (seg in segments(lid)) {
                adj.getOrPut(seg.fromID) { mutableListOf() }.add(seg.toID to seg)
                adj.getOrPut(seg.toID) { mutableListOf() }.add(seg.fromID to seg)
                stSet.add(seg.fromID)
                stSet.add(seg.toID)
            }
            lineAdj[lid] = adj
            lineStationSets[lid] = stSet
        }

        if (lineStationSets[orderedLineIDs[0]]?.contains(originID) != true ||
            lineStationSets[orderedLineIDs[k - 1]]?.contains(destID) != true
        ) return null

        data class State(val station: Int, val stage: Int)
        data class Entry(val cost: Double, val state: State)

        val start = State(originID, 0)
        val goal = State(destID, k - 1)
        val dist = HashMap<State, Double>()
        val prevState = HashMap<State, State>()
        val prevSeg = HashMap<State, MetroTrackSegment>()
        val visited = HashSet<State>()
        val pq = PriorityQueue<Entry>(compareBy { it.cost })

        dist[start] = 0.0
        pq.add(Entry(0.0, start))

        while (pq.isNotEmpty()) {
            val (cost, state) = pq.poll()!!
            if (!visited.add(state)) continue
            if (state == goal) break

            val s = state.stage
            val u = state.station
            val lid = orderedLineIDs[s]

            for ((nextStation, seg) in lineAdj[lid]?.get(u).orEmpty()) {
                val next = State(nextStation, s)
                val nd = cost + max(0.05, seg.distanceKm)
                if (nd < (dist[next] ?: Double.POSITIVE_INFINITY)) {
                    dist[next] = nd
                    prevState[next] = state
                    prevSeg[next] = seg
                    pq.add(Entry(nd, next))
                }
            }

            if (s + 1 < k) {
                val nextLine = orderedLineIDs[s + 1]
                if (lineStationSets[nextLine]?.contains(u) == true) {
                    val next = State(u, s + 1)
                    val penalty = if (u in preferredTransfers) 0.0001 else 0.005
                    val nd = cost + penalty
                    if (nd < (dist[next] ?: Double.POSITIVE_INFINITY)) {
                        dist[next] = nd
                        prevState[next] = state
                        prevSeg.remove(next)
                        pq.add(Entry(nd, next))
                    }
                }
            }
        }

        if (!dist.containsKey(goal)) return null
        val result = ArrayList<MetroTrackSegment>()
        var cur = goal
        while (cur != start) {
            val prev = prevState[cur] ?: break
            prevSeg[cur]?.let { result.add(it) }
            cur = prev
        }
        result.reverse()
        return result
    }

    private fun weightedPathSegments(
        from: Int,
        to: Int,
        preferredLineIDs: Set<Int>?,
        preferPassEligibleOnly: Boolean
    ): List<MetroTrackSegment> {
        if (from == to || from !in stations.indices || to !in stations.indices) return emptyList()

        data class WEdge(val to: Int, val seg: MetroTrackSegment, val weight: Double)
        val adj = Array(stations.size) { mutableListOf<WEdge>() }
        for (seg in allSegments) {
            val base = max(0.1, seg.distanceKm)
            val mult = when {
                preferredLineIDs != null -> if (seg.lineID in preferredLineIDs) 1.0 else 50.0
                preferPassEligibleOnly -> if (line(seg.lineID)?.kind?.isPassEligible != false) 1.0 else 25.0
                else -> 1.0
            }
            val w = base * mult
            adj[seg.fromID].add(WEdge(seg.toID, seg, w))
            adj[seg.toID].add(WEdge(seg.fromID, seg, w))
        }

        val dist = DoubleArray(stations.size) { Double.POSITIVE_INFINITY }
        val prevNode = IntArray(stations.size) { -1 }
        val prevSeg = arrayOfNulls<MetroTrackSegment>(stations.size)
        val visited = BooleanArray(stations.size)

        data class Entry(val cost: Double, val node: Int)
        val pq = PriorityQueue<Entry>(compareBy { it.cost })
        dist[from] = 0.0
        pq.add(Entry(0.0, from))

        while (pq.isNotEmpty()) {
            val (cost, u) = pq.poll()!!
            if (visited[u]) continue
            visited[u] = true
            if (u == to) break
            for (e in adj[u]) {
                val nd = cost + e.weight
                if (nd < dist[e.to]) {
                    dist[e.to] = nd
                    prevNode[e.to] = u
                    prevSeg[e.to] = e.seg
                    pq.add(Entry(nd, e.to))
                }
            }
        }

        if (!dist[to].isFinite()) return emptyList()
        val result = ArrayList<MetroTrackSegment>()
        var cur = to
        while (cur != from && cur >= 0) {
            val seg = prevSeg[cur] ?: break
            result.add(seg)
            cur = prevNode[cur]
        }
        result.reverse()
        return result
    }

    companion object {
        private fun buildTrackSections(
            line: FullMapLineInfo,
            segments: List<MetroTrackSegment>,
            stations: List<FullMapStation>
        ): List<MetroLineTrackSection> {
            if (segments.isEmpty()) return emptyList()
            val adj = HashMap<Int, MutableList<Pair<Int, MetroTrackSegment>>>()
            for (seg in segments) {
                adj.getOrPut(seg.fromID) { mutableListOf() }.add(seg.toID to seg)
                adj.getOrPut(seg.toID) { mutableListOf() }.add(seg.fromID to seg)
            }

            val endpoints = adj.filter { it.value.size == 1 }.keys.toList()
            val forks = adj.filter { it.value.size >= 3 }.keys.toList()
            fun nameOf(id: Int): String = stations.getOrNull(id)?.name ?: ""

            // Case 1: Closed Loop (Line 4)
            if (endpoints.isEmpty()) {
                val start = line.stationIDs.firstOrNull() ?: segments[0].fromID
                val orderedStations = mutableListOf(start)
                val orderedSegs = mutableListOf<MetroTrackSegment>()
                val usedKeys = HashSet<String>()
                var cur = start

                while (usedKeys.size < segments.size) {
                    val candidates = adj[cur].orEmpty().filter { it.second.key !in usedKeys }
                    val chosen = if (orderedSegs.isEmpty() && line.stationIDs.size > 1) {
                        val pref = line.stationIDs[1]
                        candidates.firstOrNull { it.first == pref } ?: candidates.firstOrNull()
                    } else {
                        candidates.firstOrNull()
                    } ?: break
                    usedKeys.add(chosen.second.key)
                    orderedSegs.add(chosen.second)
                    if (chosen.first != start) orderedStations.add(chosen.first)
                    cur = chosen.first
                }
                return listOf(
                    MetroLineTrackSection(
                        id = "full-${line.id}-loop",
                        title = "环线（共 ${orderedSegs.size} 段）",
                        isBranch = false,
                        isLoop = true,
                        stationIDs = orderedStations,
                        segments = orderedSegs
                    )
                )
            }

            fun traceLeg(
                start: Int,
                firstStep: Pair<Int, MetroTrackSegment>,
                stopAt: Set<Int>
            ): Pair<List<Int>, List<MetroTrackSegment>> {
                val nodes = mutableListOf(start, firstStep.first)
                val segs = mutableListOf(firstStep.second)
                var prev = start
                var cur = firstStep.first
                while (cur !in stopAt) {
                    val nexts = adj[cur].orEmpty().filter { it.first != prev }
                    if (nexts.size != 1) break
                    val next = nexts[0]
                    nodes.add(next.first)
                    segs.add(next.second)
                    prev = cur
                    cur = next.first
                }
                return nodes to segs
            }

            // Case 2: Y-branch (Lines 5, 10, 11)
            val fork = forks.firstOrNull()
            if (fork != null) {
                val legs = adj[fork].orEmpty()
                    .map { traceLeg(fork, it, setOf(fork)) }
                    .sortedByDescending { it.second.size }
                if (legs.size >= 2) {
                    val legA = legs[0]
                    val legB = legs[1]
                    val mainNodes = legA.first.reversed() + legB.first.drop(1)
                    val mainSegs = legA.second.reversed() + legB.second
                    val mainTitle = "主线 · ${nameOf(mainNodes.firstOrNull() ?: fork)} ↔ ${nameOf(mainNodes.lastOrNull() ?: fork)}"

                    val sections = mutableListOf(
                        MetroLineTrackSection(
                            id = "full-${line.id}-main",
                            title = mainTitle,
                            isBranch = false,
                            isLoop = false,
                            stationIDs = mainNodes,
                            segments = mainSegs
                        )
                    )
                    legs.drop(2).forEachIndexed { idx, branch ->
                        val endName = nameOf(branch.first.lastOrNull() ?: fork)
                        sections.add(
                            MetroLineTrackSection(
                                id = "full-${line.id}-branch-$idx",
                                title = "支线 · ${nameOf(fork)} → $endName",
                                isBranch = true,
                                isLoop = false,
                                stationIDs = branch.first,
                                segments = branch.second
                            )
                        )
                    }
                    return sections
                }
            }

            // Case 3: Linear line
            val preferredStart = line.stationIDs.firstOrNull()?.takeIf { it in endpoints } ?: endpoints[0]
            val firstStep = adj[preferredStart]?.firstOrNull() ?: return emptyList()
            val traced = traceLeg(preferredStart, firstStep, emptySet())
            val title = "${nameOf(traced.first.firstOrNull() ?: preferredStart)} ↔ ${nameOf(traced.first.lastOrNull() ?: preferredStart)}"
            return listOf(
                MetroLineTrackSection(
                    id = "full-${line.id}-linear",
                    title = title,
                    isBranch = false,
                    isLoop = false,
                    stationIDs = traced.first,
                    segments = traced.second
                )
            )
        }
    }
}
