import Foundation
import SwiftUI

struct MetroLineInfo: Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let shortName: String
    let hexColor: String
    let stationIDs: [Int]

    var color: Color { Color(metroHex: hexColor) }

    var usesDarkForeground: Bool {
        let upper = hexColor.uppercased()
        return upper == "#FCD600" || upper == "#DAC17D" || upper == "#98D1C0"
    }
}

struct MetroStation: Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let fullPinyin: String
    let initials: String
    let lineIDs: [Int]
}

struct MetroRouteSegment: Identifiable, Hashable, Sendable {
    let id: Int
    let lineID: Int
    let fromStationID: Int
    let toStationID: Int
    let stops: Int
}

struct MetroRouteResult: Hashable, Sendable {
    let originID: Int
    let destinationID: Int
    let distanceKm: Double
    let stops: Int
    let segments: [MetroRouteSegment]
    let fare2026: Int
    let fareOld: Int

    var transferCount: Int {
        max(0, segments.count - 1)
    }
}

/// Atomic rail segment between two adjacent stations on a specific line, used for manual check-in.
struct MetroTrackSegment: Identifiable, Hashable, Sendable {
    let key: String
    let lineID: Int
    let fromID: Int
    let toID: Int
    let distanceKm: Double
    let waypoints: [CGPoint]

    init(
        key: String,
        lineID: Int,
        fromID: Int,
        toID: Int,
        distanceKm: Double,
        waypoints: [CGPoint] = []
    ) {
        self.key = key
        self.lineID = lineID
        self.fromID = fromID
        self.toID = toID
        self.distanceKm = distanceKm
        self.waypoints = waypoints
    }

    var id: String { key }
}

/// A continuous visual branch or loop section of a metro line for schematic check-in rendering.
struct MetroLineTrackSection: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let isBranch: Bool
    let isLoop: Bool
    let stationIDs: [Int]
    let segments: [MetroTrackSegment]
}

final class MetroNetwork: Sendable {
    static let shared = MetroNetwork()

    struct Edge: Sendable {
        let to: Int
        let distanceKm: Double
        let lineID: Int
    }

    let lines: [MetroLineInfo]
    let stations: [MetroStation]
    let allSegments: [MetroTrackSegment]
    let segmentByKey: [String: MetroTrackSegment]
    let segmentsByLine: [Int: [MetroTrackSegment]]
    let sectionsByLine: [Int: [MetroLineTrackSection]]
    let totalNetworkDistanceKm: Double
    private let adjacency: [[Edge]]
    private let nameIndex: [String: Int]
    private let lineNameIndex: [String: Int]

    static let popularRoutes: [(String, String)] = [
        ("人民广场", "张江高科"),
        ("莘庄", "人民广场"),
        ("陆家嘴", "张江高科"),
        ("虹桥火车站", "陆家嘴"),
        ("松江新城", "漕河泾开发区"),
        ("嘉定北", "静安寺"),
        ("滴水湖", "龙阳路"),
    ]

    private init() {
        struct RawNetwork: Decodable {
            let lines: [RawLine]
            let stations: [RawStation]
            let edges: [RawEdge]

            struct RawLine: Decodable {
                let name: String
                let color: String
                let stationIDs: [Int]

                init(from decoder: Decoder) throws {
                    var c = try decoder.unkeyedContainer()
                    name = try c.decode(String.self)
                    color = try c.decode(String.self)
                    stationIDs = try c.decode([Int].self)
                }
            }

            struct RawStation: Decodable {
                let name: String
                let fullPinyin: String
                let initials: String
                let lineIDs: [Int]

                init(from decoder: Decoder) throws {
                    var c = try decoder.unkeyedContainer()
                    name = try c.decode(String.self)
                    fullPinyin = try c.decode(String.self)
                    initials = try c.decode(String.self)
                    lineIDs = try c.decode([Int].self)
                }
            }

            struct RawEdge: Decodable {
                let u: Int
                let v: Int
                let dist: Double
                let lineID: Int
                let waypoints: [[Double]]

                init(from decoder: Decoder) throws {
                    var c = try decoder.unkeyedContainer()
                    u = try c.decode(Int.self)
                    v = try c.decode(Int.self)
                    dist = try c.decode(Double.self)
                    lineID = try c.decode(Int.self)
                    waypoints = (try? c.decode([[Double]].self)) ?? []
                }
            }
        }

        guard let url = Bundle.main.url(forResource: "shmetro_compact", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let raw = try? JSONDecoder().decode(RawNetwork.self, from: data) else {
            self.lines = []
            self.stations = []
            self.allSegments = []
            self.segmentByKey = [:]
            self.segmentsByLine = [:]
            self.sectionsByLine = [:]
            self.totalNetworkDistanceKm = 0
            self.adjacency = []
            self.nameIndex = [:]
            self.lineNameIndex = [:]
            return
        }

        let builtLines = raw.lines.enumerated().map { idx, item in
            MetroLineInfo(
                id: idx,
                name: item.name,
                shortName: item.name.replacingOccurrences(of: "号线", with: ""),
                hexColor: item.color,
                stationIDs: item.stationIDs
            )
        }
        self.lines = builtLines

        let builtStations = raw.stations.enumerated().map { idx, item in
            MetroStation(
                id: idx,
                name: item.name,
                fullPinyin: item.fullPinyin,
                initials: item.initials,
                lineIDs: item.lineIDs
            )
        }
        self.stations = builtStations

        var map: [String: Int] = [:]
        map.reserveCapacity(raw.stations.count)
        for (idx, st) in raw.stations.enumerated() {
            map[st.name] = idx
        }
        self.nameIndex = map

        var lMap: [String: Int] = [:]
        lMap.reserveCapacity(builtLines.count)
        for line in builtLines {
            lMap[line.name] = line.id
        }
        self.lineNameIndex = lMap

        var adj = Array(repeating: [Edge](), count: raw.stations.count)
        var builtSegments: [MetroTrackSegment] = []
        var segMap: [String: MetroTrackSegment] = [:]
        var segsByLine: [Int: [MetroTrackSegment]] = [:]
        var totalKm = 0.0

        for edge in raw.edges {
            if edge.u >= 0 && edge.u < adj.count && edge.v >= 0 && edge.v < adj.count {
                adj[edge.u].append(Edge(to: edge.v, distanceKm: edge.dist, lineID: edge.lineID))
                adj[edge.v].append(Edge(to: edge.u, distanceKm: edge.dist, lineID: edge.lineID))

                let lineName = edge.lineID < builtLines.count ? builtLines[edge.lineID].name : "L\(edge.lineID)"
                let key = Self.canonicalSegmentKey(
                    lineName: lineName,
                    stationA: builtStations[edge.u].name,
                    stationB: builtStations[edge.v].name
                )
                if segMap[key] == nil {
                    let seg = MetroTrackSegment(
                        key: key,
                        lineID: edge.lineID,
                        fromID: edge.u,
                        toID: edge.v,
                        distanceKm: edge.dist
                    )
                    builtSegments.append(seg)
                    segMap[key] = seg
                    segsByLine[edge.lineID, default: []].append(seg)
                    totalKm += edge.dist
                }
            }
        }
        self.adjacency = adj
        self.allSegments = builtSegments
        self.segmentByKey = segMap
        self.segmentsByLine = segsByLine
        self.totalNetworkDistanceKm = totalKm

        var builtSections: [Int: [MetroLineTrackSection]] = [:]
        for line in builtLines {
            builtSections[line.id] = Self.buildTrackSections(
                for: line,
                segments: segsByLine[line.id] ?? [],
                stations: builtStations
            )
        }
        self.sectionsByLine = builtSections
    }

    static func canonicalSegmentKey(lineName: String, stationA: String, stationB: String) -> String {
        stationA <= stationB
            ? "\(lineName)|\(stationA)|\(stationB)"
            : "\(lineName)|\(stationB)|\(stationA)"
    }

    func lineID(named name: String) -> Int? {
        lineNameIndex[name]
    }

    func sections(for lineID: Int) -> [MetroLineTrackSection] {
        sectionsByLine[lineID] ?? []
    }

    func segments(for lineID: Int) -> [MetroTrackSegment] {
        segmentsByLine[lineID] ?? []
    }

    /// Shortest path strictly along a single line (supports linear chains, Y-branches, and Line 4 loop).
    func linePathSegments(lineID: Int, from startID: Int, to endID: Int) -> [MetroTrackSegment] {
        guard startID != endID else { return [] }
        let lineSegs = segments(for: lineID)
        guard !lineSegs.isEmpty else { return [] }

        var lineAdj: [Int: [(to: Int, seg: MetroTrackSegment)]] = [:]
        for seg in lineSegs {
            lineAdj[seg.fromID, default: []].append((seg.toID, seg))
            lineAdj[seg.toID, default: []].append((seg.fromID, seg))
        }
        guard lineAdj[startID] != nil, lineAdj[endID] != nil else { return [] }

        var visited: Set<Int> = [startID]
        var prevNode: [Int: Int] = [:]
        var prevSeg: [Int: MetroTrackSegment] = [:]
        var queue: [Int] = [startID]
        var head = 0
        var found = false

        while head < queue.count {
            let u = queue[head]
            head += 1
            if u == endID {
                found = true
                break
            }
            for item in lineAdj[u] ?? [] where !visited.contains(item.to) {
                visited.insert(item.to)
                prevNode[item.to] = u
                prevSeg[item.to] = item.seg
                queue.append(item.to)
            }
        }
        guard found else { return [] }

        var result: [MetroTrackSegment] = []
        var cur = endID
        while cur != startID, let seg = prevSeg[cur], let prev = prevNode[cur] {
            result.append(seg)
            cur = prev
        }
        result.reverse()
        return result
    }

    private static func buildTrackSections(
        for line: MetroLineInfo,
        segments: [MetroTrackSegment],
        stations: [MetroStation]
    ) -> [MetroLineTrackSection] {
        guard !segments.isEmpty else { return [] }

        var lineAdj: [Int: [(to: Int, seg: MetroTrackSegment)]] = [:]
        for seg in segments {
            lineAdj[seg.fromID, default: []].append((seg.toID, seg))
            lineAdj[seg.toID, default: []].append((seg.fromID, seg))
        }

        let endpoints = lineAdj.filter { $0.value.count == 1 }.map(\.key)
        let forks = lineAdj.filter { $0.value.count >= 3 }.map(\.key)

        func nameOf(_ id: Int) -> String {
            (id >= 0 && id < stations.count) ? stations[id].name : ""
        }

        // Case 1: Closed loop line (e.g., Line 4)
        if endpoints.isEmpty {
            let start = line.stationIDs.first ?? segments[0].fromID
            var orderedStations: [Int] = [start]
            var orderedSegs: [MetroTrackSegment] = []
            var usedKeys: Set<String> = []
            var cur = start

            while usedKeys.count < segments.count {
                let candidates = (lineAdj[cur] ?? []).filter { !usedKeys.contains($0.seg.key) }
                // Prefer following stationIDs order on the first step
                let chosen: (to: Int, seg: MetroTrackSegment)?
                if orderedSegs.isEmpty, line.stationIDs.count > 1 {
                    let preferredNext = line.stationIDs[1]
                    chosen = candidates.first(where: { $0.to == preferredNext }) ?? candidates.first
                } else {
                    chosen = candidates.first
                }
                guard let next = chosen else { break }
                usedKeys.insert(next.seg.key)
                orderedSegs.append(next.seg)
                if next.to != start {
                    orderedStations.append(next.to)
                }
                cur = next.to
            }

            return [
                MetroLineTrackSection(
                    id: "\(line.id)-loop",
                    title: "环线（共 \(orderedSegs.count) 段）",
                    isBranch: false,
                    isLoop: true,
                    stationIDs: orderedStations,
                    segments: orderedSegs
                )
            ]
        }

        // Helper to trace a simple chain from a start node until hitting a stop node or dead-end
        func traceLeg(from start: Int, firstStep: (to: Int, seg: MetroTrackSegment), stopAt: Set<Int>) -> (nodes: [Int], segs: [MetroTrackSegment]) {
            var nodes = [start, firstStep.to]
            var segs = [firstStep.seg]
            var prev = start
            var cur = firstStep.to
            while !stopAt.contains(cur) {
                let nexts = (lineAdj[cur] ?? []).filter { $0.to != prev }
                guard nexts.count == 1, let next = nexts.first else { break }
                nodes.append(next.to)
                segs.append(next.seg)
                prev = cur
                cur = next.to
            }
            return (nodes, segs)
        }

        // Case 2: Y-branch line (Lines 5, 10, 11)
        if let fork = forks.first {
            let legs = (lineAdj[fork] ?? []).map { step in
                traceLeg(from: fork, firstStep: step, stopAt: [fork])
            }.sorted { $0.segs.count > $1.segs.count }

            if legs.count >= 2 {
                // Combine the two longest legs through the fork as Main Line; remaining leg(s) as Branch(es)
                let legA = legs[0]
                let legB = legs[1]
                let mainNodes = Array(legA.nodes.reversed()) + Array(legB.nodes.dropFirst())
                let mainSegs = Array(legA.segs.reversed()) + legB.segs
                let mainTitle = "主线 · \(nameOf(mainNodes.first ?? fork)) ↔ \(nameOf(mainNodes.last ?? fork))"

                var sections: [MetroLineTrackSection] = [
                    MetroLineTrackSection(
                        id: "\(line.id)-main",
                        title: mainTitle,
                        isBranch: false,
                        isLoop: false,
                        stationIDs: mainNodes,
                        segments: mainSegs
                    )
                ]

                for (idx, branch) in legs.dropFirst(2).enumerated() {
                    let endName = nameOf(branch.nodes.last ?? fork)
                    sections.append(
                        MetroLineTrackSection(
                            id: "\(line.id)-branch-\(idx)",
                            title: "支线 · \(nameOf(fork)) → \(endName)",
                            isBranch: true,
                            isLoop: false,
                            stationIDs: branch.nodes,
                            segments: branch.segs
                        )
                    )
                }
                return sections
            }
        }

        // Case 3: Standard linear line
        let preferredStart = line.stationIDs.first.flatMap { endpoints.contains($0) ? $0 : nil } ?? endpoints[0]
        guard let firstStep = lineAdj[preferredStart]?.first else { return [] }
        let traced = traceLeg(from: preferredStart, firstStep: firstStep, stopAt: [])
        let title = "\(nameOf(traced.nodes.first ?? preferredStart)) ↔ \(nameOf(traced.nodes.last ?? preferredStart))"
        return [
            MetroLineTrackSection(
                id: "\(line.id)-linear",
                title: title,
                isBranch: false,
                isLoop: false,
                stationIDs: traced.nodes,
                segments: traced.segs
            )
        ]
    }

    func stationID(named name: String) -> Int? {
        nameIndex[name]
    }

    func station(for id: Int) -> MetroStation? {
        guard id >= 0 && id < stations.count else { return nil }
        return stations[id]
    }

    func line(for id: Int) -> MetroLineInfo? {
        guard id >= 0 && id < lines.count else { return nil }
        return lines[id]
    }

    /// Official 2026-12-01 Shanghai Metro Piecewise Distance Fare
    static func fare2026(distanceKm km: Double) -> Int {
        if km <= 4 { return 3 }
        if km <= 8 { return 4 }
        if km <= 12 { return 5 }
        if km <= 16 { return 6 }
        if km <= 23 { return 7 }
        if km <= 30 { return 8 }
        if km <= 40 { return 9 }
        if km <= 50 { return 10 }
        return 10 + Int(ceil((km - 50.0) / 15.0))
    }

    /// Legacy Pre-2026-12-01 Fare
    static func fareOld(distanceKm km: Double) -> Int {
        if km <= 6 { return 3 }
        return 3 + Int(ceil((km - 6.0) / 10.0))
    }

    /// Search stations by Chinese name, full Pinyin, Pinyin initials (e.g. `rmgc`, `zjgk`), or line name,
    /// optionally scoped to a specific metro line in geographic order.
    func searchStations(query: String, lineID: Int?) -> [MetroStation] {
        let q = query
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: " ", with: "")

        let pool: [Int] = if let lineID, let line = line(for: lineID) {
            line.stationIDs
        } else {
            Array(stations.indices)
        }

        if q.isEmpty {
            if lineID != nil {
                return pool.compactMap { station(for: $0) }
            }
            return stations.sorted { a, b in
                if a.lineIDs.count != b.lineIDs.count {
                    return a.lineIDs.count > b.lineIDs.count
                }
                return a.id < b.id
            }
        }

        var scored: [(station: MetroStation, score: Int)] = []
        scored.reserveCapacity(64)

        for idx in pool {
            guard let st = station(for: idx) else { continue }
            let nameLow = st.name.lowercased()
            let lineMatch = st.lineIDs.contains { lid in
                line(for: lid)?.name.lowercased().contains(q) == true
            }

            let score: Int? = if nameLow == q {
                -20
            } else if nameLow.hasPrefix(q) {
                0
            } else if st.initials == q {
                1
            } else if st.initials.hasPrefix(q) {
                2
            } else if st.fullPinyin.hasPrefix(q) {
                3
            } else if nameLow.contains(q) {
                4
            } else if st.initials.contains(q) {
                5
            } else if st.fullPinyin.contains(q) {
                6
            } else if lineMatch {
                7
            } else {
                nil
            }

            if let score {
                scored.append((st, score))
            }
        }

        scored.sort { a, b in
            if a.score != b.score { return a.score < b.score }
            if a.station.lineIDs.count != b.station.lineIDs.count {
                return a.station.lineIDs.count > b.station.lineIDs.count
            }
            return a.station.id < b.station.id
        }

        return scored.map(\.station)
    }

    /// Shortest rail mileage path via Dijkstra (with tiny 1m same-line tiebreaker for shared tracks).
    func shortestRoute(from startID: Int, to endID: Int) -> MetroRouteResult? {
        let count = stations.count
        guard startID >= 0, startID < count, endID >= 0, endID < count else { return nil }
        if startID == endID {
            return MetroRouteResult(
                originID: startID,
                destinationID: endID,
                distanceKm: 0,
                stops: 0,
                segments: [],
                fare2026: 3,
                fareOld: 3
            )
        }

        var dist = Array(repeating: Double.infinity, count: count)
        var prevNode = Array(repeating: -1, count: count)
        var prevLine = Array(repeating: -1, count: count)
        var visited = Array(repeating: false, count: count)

        dist[startID] = 0
        // Simple binary min-heap of (distance, node, lineID)
        var heap: [(Double, Int, Int)] = [(0, startID, -1)]

        func push(_ item: (Double, Int, Int)) {
            heap.append(item)
            var i = heap.count - 1
            while i > 0 {
                let p = (i - 1) >> 1
                if heap[p].0 <= heap[i].0 { break }
                heap.swapAt(p, i)
                i = p
            }
        }

        func pop() -> (Double, Int, Int) {
            let top = heap[0]
            let last = heap.removeLast()
            if !heap.isEmpty {
                heap[0] = last
                var i = 0
                while true {
                    let l = (i << 1) + 1
                    let r = l + 1
                    var s = i
                    if l < heap.count && heap[l].0 < heap[s].0 { s = l }
                    if r < heap.count && heap[r].0 < heap[s].0 { s = r }
                    if s == i { break }
                    heap.swapAt(i, s)
                    i = s
                }
            }
            return top
        }

        while !heap.isEmpty {
            let (d, u, curLine) = pop()
            if visited[u] { continue }
            visited[u] = true
            if u == endID { break }

            for e in adjacency[u] where !visited[e.to] {
                let tie = (curLine != -1 && curLine != e.lineID) ? 0.001 : 0.0
                let nd = d + e.distanceKm + tie
                if nd < dist[e.to] {
                    dist[e.to] = nd
                    prevNode[e.to] = u
                    prevLine[e.to] = e.lineID
                    push((nd, e.to, e.lineID))
                }
            }
        }

        guard dist[endID].isFinite else { return nil }

        var pathNodes: [Int] = []
        var pathLines: [Int] = []
        var cur = endID
        while cur != -1 {
            pathNodes.append(cur)
            if prevNode[cur] != -1 {
                pathLines.append(prevLine[cur])
            }
            cur = prevNode[cur]
        }
        pathNodes.reverse()
        pathLines.reverse()

        var exactDist = 0.0
        for i in 0..<pathLines.count {
            let u = pathNodes[i]
            let v = pathNodes[i + 1]
            let lid = pathLines[i]
            if let edge = adjacency[u].first(where: { $0.to == v && $0.lineID == lid })
                ?? adjacency[u].first(where: { $0.to == v }) {
                exactDist += edge.distanceKm
            }
        }

        var segments: [MetroRouteSegment] = []
        for i in 0..<pathLines.count {
            let lid = pathLines[i]
            let fromID = pathNodes[i]
            let toID = pathNodes[i + 1]
            if let last = segments.last, last.lineID == lid {
                segments[segments.count - 1] = MetroRouteSegment(
                    id: last.id,
                    lineID: lid,
                    fromStationID: last.fromStationID,
                    toStationID: toID,
                    stops: last.stops + 1
                )
            } else {
                segments.append(
                    MetroRouteSegment(
                        id: segments.count,
                        lineID: lid,
                        fromStationID: fromID,
                        toStationID: toID,
                        stops: 1
                    )
                )
            }
        }

        return MetroRouteResult(
            originID: startID,
            destinationID: endID,
            distanceKm: exactDist,
            stops: pathLines.count,
            segments: segments,
            fare2026: Self.fare2026(distanceKm: exactDist),
            fareOld: Self.fareOld(distanceKm: exactDist)
        )
    }
}

// MARK: - Full 24-Line Shanghai Rail Transit Network (Metro + Maglev + Suburban + Jinshan Railway)

enum RailLineKind: String, Codable, Hashable, Sendable {
    case metro
    case chongming
    case maglev
    case suburban
    case railway

    var badgeText: String? {
        switch self {
        case .metro: nil
        case .chongming: "崇明线"
        case .maglev: "磁浮"
        case .suburban: "市域铁"
        case .railway: "金山铁路"
        }
    }

    var isPassEligible: Bool {
        self == .metro
    }
}

struct FullMapLineInfo: Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let shortName: String
    let hexColor: String
    let kind: RailLineKind
    let stationIDs: [Int]

    var color: Color { Color(metroHex: hexColor) }

    var usesDarkForeground: Bool {
        let upper = hexColor.uppercased()
        return upper == "#FCD600" || upper == "#DAC17D" || upper == "#98D1C0"
    }
}

struct FullMapStation: Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let fullPinyin: String
    let initials: String
    let lineIDs: [Int]
    let x: Double
    let y: Double

    var point: CGPoint { CGPoint(x: x, y: y) }
    var isTransfer: Bool { lineIDs.count > 1 }
}

final class MetroFullMapNetwork: Sendable {
    static let shared = MetroFullMapNetwork()

    let canvasWidth: CGFloat
    let canvasHeight: CGFloat
    let lines: [FullMapLineInfo]
    let stations: [FullMapStation]
    let allSegments: [MetroTrackSegment]
    let segmentByKey: [String: MetroTrackSegment]
    let segmentsByLine: [Int: [MetroTrackSegment]]
    let sectionsByLine: [Int: [MetroLineTrackSection]]
    let totalNetworkDistanceKm: Double

    private let nameIndex: [String: Int]
    private let lineNameIndex: [String: Int]

    private init() {
        struct RawFullMap: Decodable {
            let width: Double
            let height: Double
            let lines: [RawLine]
            let stations: [RawStation]
            let edges: [RawEdge]

            struct RawLine: Decodable {
                let name: String
                let color: String
                let kind: String
                let stationIDs: [Int]

                init(from decoder: Decoder) throws {
                    var c = try decoder.unkeyedContainer()
                    name = try c.decode(String.self)
                    color = try c.decode(String.self)
                    kind = try c.decode(String.self)
                    stationIDs = try c.decode([Int].self)
                }
            }

            struct RawStation: Decodable {
                let name: String
                let fullPinyin: String
                let initials: String
                let lineIDs: [Int]
                let x: Double
                let y: Double

                init(from decoder: Decoder) throws {
                    var c = try decoder.unkeyedContainer()
                    name = try c.decode(String.self)
                    fullPinyin = try c.decode(String.self)
                    initials = try c.decode(String.self)
                    lineIDs = try c.decode([Int].self)
                    x = try c.decode(Double.self)
                    y = try c.decode(Double.self)
                }
            }

            struct RawEdge: Decodable {
                let u: Int
                let v: Int
                let dist: Double
                let lineID: Int
                let waypoints: [[Double]]

                init(from decoder: Decoder) throws {
                    var c = try decoder.unkeyedContainer()
                    u = try c.decode(Int.self)
                    v = try c.decode(Int.self)
                    dist = try c.decode(Double.self)
                    lineID = try c.decode(Int.self)
                    waypoints = (try? c.decode([[Double]].self)) ?? []
                }
            }
        }

        guard let url = Bundle.main.url(forResource: "shmetro_full_map", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let raw = try? JSONDecoder().decode(RawFullMap.self, from: data) else {
            self.canvasWidth = 1400
            self.canvasHeight = 1100
            self.lines = []
            self.stations = []
            self.allSegments = []
            self.segmentByKey = [:]
            self.segmentsByLine = [:]
            self.sectionsByLine = [:]
            self.totalNetworkDistanceKm = 0
            self.nameIndex = [:]
            self.lineNameIndex = [:]
            return
        }

        self.canvasWidth = CGFloat(raw.width)
        self.canvasHeight = CGFloat(raw.height)

        let builtLines: [FullMapLineInfo] = raw.lines.enumerated().map { idx, item in
            let short: String = switch item.name {
            case "机场联络线": "机场线"
            case "金山铁路": "金山"
            case "磁浮线": "磁浮"
            case "南汇线": "南汇"
            case "浦江线": "浦江"
            default: item.name.replacingOccurrences(of: "号线", with: "")
            }
            return FullMapLineInfo(
                id: idx,
                name: item.name,
                shortName: short,
                hexColor: item.color,
                kind: RailLineKind(rawValue: item.kind) ?? .metro,
                stationIDs: item.stationIDs
            )
        }
        self.lines = builtLines

        let builtStations: [FullMapStation] = raw.stations.enumerated().map { idx, item in
            FullMapStation(
                id: idx,
                name: item.name,
                fullPinyin: item.fullPinyin,
                initials: item.initials,
                lineIDs: item.lineIDs,
                x: item.x,
                y: item.y
            )
        }
        self.stations = builtStations

        var sMap: [String: Int] = [:]
        sMap.reserveCapacity(builtStations.count)
        for st in builtStations { sMap[st.name] = st.id }
        self.nameIndex = sMap

        var lMap: [String: Int] = [:]
        lMap.reserveCapacity(builtLines.count)
        for l in builtLines { lMap[l.name] = l.id }
        self.lineNameIndex = lMap

        var builtSegments: [MetroTrackSegment] = []
        var segMap: [String: MetroTrackSegment] = [:]
        var segsByLine: [Int: [MetroTrackSegment]] = [:]
        var totalKm = 0.0

        for edge in raw.edges {
            guard edge.u >= 0, edge.u < builtStations.count,
                  edge.v >= 0, edge.v < builtStations.count else { continue }
            let lineName = edge.lineID < builtLines.count ? builtLines[edge.lineID].name : "L\(edge.lineID)"
            let key = MetroNetwork.canonicalSegmentKey(
                lineName: lineName,
                stationA: builtStations[edge.u].name,
                stationB: builtStations[edge.v].name
            )
            if segMap[key] == nil {
                let pts = edge.waypoints.compactMap { pair -> CGPoint? in
                    guard pair.count >= 2 else { return nil }
                    return CGPoint(x: pair[0], y: pair[1])
                }
                let seg = MetroTrackSegment(
                    key: key,
                    lineID: edge.lineID,
                    fromID: edge.u,
                    toID: edge.v,
                    distanceKm: edge.dist,
                    waypoints: pts
                )
                builtSegments.append(seg)
                segMap[key] = seg
                segsByLine[edge.lineID, default: []].append(seg)
                totalKm += edge.dist
            }
        }
        self.allSegments = builtSegments
        self.segmentByKey = segMap
        self.segmentsByLine = segsByLine
        self.totalNetworkDistanceKm = totalKm

        var builtSections: [Int: [MetroLineTrackSection]] = [:]
        for line in builtLines {
            builtSections[line.id] = Self.buildTrackSections(
                for: line,
                segments: segsByLine[line.id] ?? [],
                stations: builtStations
            )
        }
        self.sectionsByLine = builtSections
    }

    func station(for id: Int) -> FullMapStation? {
        guard id >= 0 && id < stations.count else { return nil }
        return stations[id]
    }

    func stationID(named name: String) -> Int? {
        nameIndex[name]
    }

    func line(for id: Int) -> FullMapLineInfo? {
        guard id >= 0 && id < lines.count else { return nil }
        return lines[id]
    }

    func lineID(named name: String) -> Int? {
        lineNameIndex[name]
    }

    func segments(for lineID: Int) -> [MetroTrackSegment] {
        segmentsByLine[lineID] ?? []
    }

    func sections(for lineID: Int) -> [MetroLineTrackSection] {
        sectionsByLine[lineID] ?? []
    }

    func commonLineIDs(between stationA: Int, and stationB: Int) -> [Int] {
        guard let a = station(for: stationA), let b = station(for: stationB) else { return [] }
        let setB = Set(b.lineIDs)
        return a.lineIDs.filter { setB.contains($0) }
    }

    func linePathSegments(lineID: Int, from startID: Int, to endID: Int) -> [MetroTrackSegment] {
        guard startID != endID else { return [] }
        let lineSegs = segments(for: lineID)
        guard !lineSegs.isEmpty else { return [] }

        var lineAdj: [Int: [(to: Int, seg: MetroTrackSegment)]] = [:]
        for seg in lineSegs {
            lineAdj[seg.fromID, default: []].append((seg.toID, seg))
            lineAdj[seg.toID, default: []].append((seg.fromID, seg))
        }
        guard lineAdj[startID] != nil, lineAdj[endID] != nil else { return [] }

        var visited: Set<Int> = [startID]
        var prevNode: [Int: Int] = [:]
        var prevSeg: [Int: MetroTrackSegment] = [:]
        var queue: [Int] = [startID]
        var head = 0
        var found = false

        while head < queue.count {
            let u = queue[head]
            head += 1
            if u == endID {
                found = true
                break
            }
            for item in lineAdj[u] ?? [] where !visited.contains(item.to) {
                visited.insert(item.to)
                prevNode[item.to] = u
                prevSeg[item.to] = item.seg
                queue.append(item.to)
            }
        }
        guard found else { return [] }

        var result: [MetroTrackSegment] = []
        var cur = endID
        while cur != startID, let seg = prevSeg[cur], let prev = prevNode[cur] {
            result.append(seg)
            cur = prev
        }
        result.reverse()
        return result
    }

    /// 线路探索度百分比（0–100）：未全部打卡完前最高 99%，仅全部路段打卡后为 100%。
    func explorationPercentage(for lineID: Int, checked: Set<String>) -> Int {
        let segs = segments(for: lineID)
        guard !segs.isEmpty else { return 0 }
        let lit = segs.reduce(0) { $0 + (checked.contains($1.key) ? 1 : 0) }
        if lit <= 0 { return 0 }
        if lit >= segs.count { return 100 }
        return min(99, max(1, Int((Double(lit) / Double(segs.count) * 100.0).rounded())))
    }

    /// 根据起止站（及可选经停站）在路网拓扑中的合理换乘顺序，自动排序用户选中的乘坐线路。
    /// 例如：嘉定北 → 南京东路，勾选 2号线 + 11号线 后自动排为 [11号线, 2号线]。
    func orderLinesForTrip(
        _ lineNames: [String],
        originName: String,
        destName: String,
        viaStationNames: [String] = []
    ) -> [String] {
        var unique: [String] = []
        for name in lineNames where !name.isEmpty && !unique.contains(name) {
            unique.append(name)
        }
        guard unique.count > 1,
              let originID = stationID(named: originName),
              let destID = stationID(named: destName),
              originID != destID,
              let originStation = station(for: originID),
              let destStation = station(for: destID) else {
            return unique
        }

        var knownIDs: [Int] = []
        var unknownNames: [String] = []
        for name in unique {
            if let lid = lineID(named: name) {
                knownIDs.append(lid)
            } else {
                unknownNames.append(name)
            }
        }
        guard knownIDs.count > 1 else { return unique }

        let distFromOrigin = bfsHops(from: originID)
        let distToDest = bfsHops(from: destID)
        let originLineSet = Set(originStation.lineIDs)
        let destLineSet = Set(destStation.lineIDs)
        let viaIDs = viaStationNames.compactMap { stationID(named: $0) }

        var stationSets: [Int: Set<Int>] = [:]
        var dOrigin: [Int: Int] = [:]
        var dDest: [Int: Int] = [:]
        for lid in knownIDs {
            let stSet = Set(line(for: lid)?.stationIDs ?? [])
            stationSets[lid] = stSet
            dOrigin[lid] = stSet.map { distFromOrigin[$0] }.min() ?? 999
            dDest[lid] = stSet.map { distToDest[$0] }.min() ?? 999
        }

        func sharesTransfer(_ a: Int, _ b: Int) -> Bool {
            guard let sa = stationSets[a], let sb = stationSets[b] else { return false }
            return !sa.isDisjoint(with: sb)
        }

        let anyServesOrigin = knownIDs.contains { originLineSet.contains($0) }
        let anyServesDest = knownIDs.contains { destLineSet.contains($0) }

        if knownIDs.count <= 7 {
            struct PermScore: Comparable {
                let endpointMiss: Int
                let disconnected: Int
                let chainMiss: Int
                let chainKm: Double
                let viaInversions: Int
                let anchorHops: Int
                let inversions: Int

                static func < (lhs: PermScore, rhs: PermScore) -> Bool {
                    if lhs.endpointMiss != rhs.endpointMiss { return lhs.endpointMiss < rhs.endpointMiss }
                    if lhs.disconnected != rhs.disconnected { return lhs.disconnected < rhs.disconnected }
                    if lhs.chainMiss != rhs.chainMiss { return lhs.chainMiss < rhs.chainMiss }
                    if abs(lhs.chainKm - rhs.chainKm) > 1e-6 { return lhs.chainKm < rhs.chainKm }
                    if lhs.viaInversions != rhs.viaInversions { return lhs.viaInversions < rhs.viaInversions }
                    if lhs.anchorHops != rhs.anchorHops { return lhs.anchorHops < rhs.anchorHops }
                    return lhs.inversions < rhs.inversions
                }
            }

            var bestPerm = knownIDs
            var bestScore: PermScore? = nil

            func evaluate(_ perm: [Int]) {
                let k = perm.count
                let oMiss = (anyServesOrigin && !originLineSet.contains(perm[0])) ? 1 : 0
                let dMiss = (anyServesDest && !destLineSet.contains(perm[k - 1])) ? 1 : 0
                let endpointMiss = oMiss + dMiss

                var disconnected = 0
                for i in 0..<(k - 1) {
                    if !sharesTransfer(perm[i], perm[i + 1]) {
                        disconnected += 1
                    }
                }

                let stageSegs: [MetroTrackSegment]? = if originLineSet.contains(perm[0]) && destLineSet.contains(perm[k - 1]) {
                    stagePathSegments(orderedLineIDs: perm, from: originID, to: destID, preferredTransfers: Set(viaIDs))
                } else {
                    nil
                }
                let chainMiss = (stageSegs != nil) ? 0 : 1
                let chainKm = stageSegs?.reduce(0.0) { $0 + $1.distanceKm } ?? 1e9

                let anchorHops = (dOrigin[perm[0]] ?? 999) + (dDest[perm[k - 1]] ?? 999)

                var viaInversions = 0
                if !viaIDs.isEmpty {
                    let viaPos: [Int] = viaIDs.compactMap { vid in
                        perm.firstIndex { stationSets[$0]?.contains(vid) == true }
                    }
                    for i in 0..<viaPos.count {
                        for j in (i + 1)..<viaPos.count where viaPos[i] > viaPos[j] {
                            viaInversions += 1
                        }
                    }
                }

                var inversions = 0
                for i in 0..<k {
                    let pi = (dOrigin[perm[i]] ?? 999) - (dDest[perm[i]] ?? 999)
                    for j in (i + 1)..<k {
                        let pj = (dOrigin[perm[j]] ?? 999) - (dDest[perm[j]] ?? 999)
                        if pi > pj { inversions += 1 }
                    }
                }

                let score = PermScore(
                    endpointMiss: endpointMiss,
                    disconnected: disconnected,
                    chainMiss: chainMiss,
                    chainKm: chainKm,
                    viaInversions: viaInversions,
                    anchorHops: anchorHops,
                    inversions: inversions
                )
                if let current = bestScore {
                    if score < current {
                        bestScore = score
                        bestPerm = perm
                    }
                } else {
                    bestScore = score
                    bestPerm = perm
                }
            }

            var work = knownIDs
            func permute(_ index: Int) {
                if index == work.count {
                    evaluate(work)
                    return
                }
                for i in index..<work.count {
                    work.swapAt(index, i)
                    permute(index + 1)
                    work.swapAt(index, i)
                }
            }
            permute(0)

            return bestPerm.compactMap { line(for: $0)?.name } + unknownNames
        }

        // Fallback for >7 lines: sort by progress from origin toward destination
        let sortedIDs = knownIDs.sorted { a, b in
            let aStart = originLineSet.contains(a) ? -10_000 : (destLineSet.contains(a) ? 10_000 : 0)
            let bStart = originLineSet.contains(b) ? -10_000 : (destLineSet.contains(b) ? 10_000 : 0)
            let pa = aStart + (dOrigin[a] ?? 999) - (dDest[a] ?? 999)
            let pb = bStart + (dOrigin[b] ?? 999) - (dDest[b] ?? 999)
            return pa < pb
        }
        return sortedIDs.compactMap { line(for: $0)?.name } + unknownNames
    }

    /// 根据一条次卡乘车记录（起止站、实际线路与经停站）解析全路网应自动同步点亮的路段集合。
    func segmentsForRide(
        originName: String,
        destName: String,
        actualLineNames: [String],
        viaStationNames: [String] = []
    ) -> [MetroTrackSegment] {
        guard let originID = stationID(named: originName),
              let destID = stationID(named: destName),
              originID != destID else {
            return []
        }

        let orderedNames = orderLinesForTrip(
            actualLineNames,
            originName: originName,
            destName: destName,
            viaStationNames: viaStationNames
        )
        let orderedLineIDs = orderedNames.compactMap { lineID(named: $0) }
        let viaIDs = viaStationNames.compactMap { stationID(named: $0) }.filter { $0 != originID && $0 != destID }

        if !viaIDs.isEmpty {
            let waypoints = [originID] + viaIDs + [destID]
            let preferredSet = Set(orderedLineIDs)
            var combined: [MetroTrackSegment] = []
            for i in 0..<(waypoints.count - 1) {
                let leg = weightedPathSegments(
                    from: waypoints[i],
                    to: waypoints[i + 1],
                    preferredLineIDs: preferredSet.isEmpty ? nil : preferredSet,
                    preferPassEligibleOnly: preferredSet.isEmpty
                )
                combined.append(contentsOf: leg)
            }
            return combined
        }

        if orderedLineIDs.count == 1 {
            let single = linePathSegments(lineID: orderedLineIDs[0], from: originID, to: destID)
            if !single.isEmpty { return single }
        } else if orderedLineIDs.count >= 2 {
            if let staged = stagePathSegments(orderedLineIDs: orderedLineIDs, from: originID, to: destID) {
                return staged
            }
        }

        return weightedPathSegments(
            from: originID,
            to: destID,
            preferredLineIDs: orderedLineIDs.isEmpty ? nil : Set(orderedLineIDs),
            preferPassEligibleOnly: orderedLineIDs.isEmpty
        )
    }

    private func bfsHops(from startID: Int) -> [Int] {
        var adj: [[Int]] = Array(repeating: [], count: stations.count)
        for seg in allSegments {
            adj[seg.fromID].append(seg.toID)
            adj[seg.toID].append(seg.fromID)
        }
        var dist = Array(repeating: 999, count: stations.count)
        guard startID >= 0 && startID < stations.count else { return dist }
        dist[startID] = 0
        var queue = [startID]
        var head = 0
        while head < queue.count {
            let u = queue[head]
            head += 1
            let nextD = dist[u] + 1
            for v in adj[u] where dist[v] > nextD {
                dist[v] = nextD
                queue.append(v)
            }
        }
        return dist
    }

    private func stagePathSegments(
        orderedLineIDs: [Int],
        from originID: Int,
        to destID: Int,
        preferredTransfers: Set<Int> = []
    ) -> [MetroTrackSegment]? {
        let k = orderedLineIDs.count
        guard k >= 1 else { return nil }

        var lineAdj: [Int: [Int: [(to: Int, seg: MetroTrackSegment)]]] = [:]
        var lineStationSets: [Int: Set<Int>] = [:]
        for lid in Set(orderedLineIDs) {
            var adj: [Int: [(to: Int, seg: MetroTrackSegment)]] = [:]
            var stSet: Set<Int> = []
            for seg in segments(for: lid) {
                adj[seg.fromID, default: []].append((seg.toID, seg))
                adj[seg.toID, default: []].append((seg.fromID, seg))
                stSet.insert(seg.fromID)
                stSet.insert(seg.toID)
            }
            lineAdj[lid] = adj
            lineStationSets[lid] = stSet
        }

        guard lineStationSets[orderedLineIDs[0]]?.contains(originID) == true,
              lineStationSets[orderedLineIDs[k - 1]]?.contains(destID) == true else {
            return nil
        }

        struct State: Hashable {
            let station: Int
            let stage: Int
        }

        let start = State(station: originID, stage: 0)
        let goal = State(station: destID, stage: k - 1)
        var dist: [State: Double] = [start: 0]
        var prevState: [State: State] = [:]
        var prevSeg: [State: MetroTrackSegment] = [:]
        var visited: Set<State> = []
        var frontier: [(cost: Double, state: State)] = [(0, start)]

        while !frontier.isEmpty {
            var bestIdx = 0
            for i in 1..<frontier.count where frontier[i].cost < frontier[bestIdx].cost {
                bestIdx = i
            }
            let current = frontier.remove(at: bestIdx)
            if visited.contains(current.state) { continue }
            visited.insert(current.state)

            if current.state == goal { break }

            let s = current.state.stage
            let u = current.state.station
            let lid = orderedLineIDs[s]

            for edge in lineAdj[lid]?[u] ?? [] {
                let next = State(station: edge.to, stage: s)
                let nd = current.cost + max(0.05, edge.seg.distanceKm)
                if nd < (dist[next] ?? .infinity) {
                    dist[next] = nd
                    prevState[next] = current.state
                    prevSeg[next] = edge.seg
                    frontier.append((nd, next))
                }
            }

            if s + 1 < k {
                let nextLine = orderedLineIDs[s + 1]
                if lineStationSets[nextLine]?.contains(u) == true {
                    let next = State(station: u, stage: s + 1)
                    let penalty = preferredTransfers.contains(u) ? 0.0001 : 0.005
                    let nd = current.cost + penalty
                    if nd < (dist[next] ?? .infinity) {
                        dist[next] = nd
                        prevState[next] = current.state
                        prevSeg.removeValue(forKey: next)
                        frontier.append((nd, next))
                    }
                }
            }
        }

        guard dist[goal] != nil else { return nil }

        var result: [MetroTrackSegment] = []
        var cur = goal
        while cur != start, let prev = prevState[cur] {
            if let seg = prevSeg[cur] {
                result.append(seg)
            }
            cur = prev
        }
        result.reverse()
        return result
    }

    private func weightedPathSegments(
        from originID: Int,
        to destID: Int,
        preferredLineIDs: Set<Int>?,
        preferPassEligibleOnly: Bool
    ) -> [MetroTrackSegment] {
        guard originID != destID,
              originID >= 0, originID < stations.count,
              destID >= 0, destID < stations.count else { return [] }

        var adj: [[(to: Int, seg: MetroTrackSegment, weight: Double)]] = Array(repeating: [], count: stations.count)
        for seg in allSegments {
            let base = max(0.1, seg.distanceKm)
            let mult: Double
            if let preferredLineIDs {
                mult = preferredLineIDs.contains(seg.lineID) ? 1.0 : 50.0
            } else if preferPassEligibleOnly {
                let eligible = line(for: seg.lineID)?.kind.isPassEligible ?? true
                mult = eligible ? 1.0 : 25.0
            } else {
                mult = 1.0
            }
            let w = base * mult
            adj[seg.fromID].append((seg.toID, seg, w))
            adj[seg.toID].append((seg.fromID, seg, w))
        }

        var dist = Array(repeating: Double.infinity, count: stations.count)
        var prevNode = Array(repeating: -1, count: stations.count)
        var prevSeg: [MetroTrackSegment?] = Array(repeating: nil, count: stations.count)
        var visited = Array(repeating: false, count: stations.count)
        dist[originID] = 0
        var frontier: [(cost: Double, node: Int)] = [(0, originID)]

        while !frontier.isEmpty {
            var bestIdx = 0
            for i in 1..<frontier.count where frontier[i].cost < frontier[bestIdx].cost {
                bestIdx = i
            }
            let cur = frontier.remove(at: bestIdx)
            if visited[cur.node] { continue }
            visited[cur.node] = true
            if cur.node == destID { break }

            for e in adj[cur.node] {
                let nd = cur.cost + e.weight
                if nd < dist[e.to] {
                    dist[e.to] = nd
                    prevNode[e.to] = cur.node
                    prevSeg[e.to] = e.seg
                    frontier.append((nd, e.to))
                }
            }
        }

        guard dist[destID].isFinite else { return [] }
        var result: [MetroTrackSegment] = []
        var cur = destID
        while cur != originID, cur >= 0, let seg = prevSeg[cur] {
            result.append(seg)
            cur = prevNode[cur]
        }
        result.reverse()
        return result
    }

    private static func buildTrackSections(
        for line: FullMapLineInfo,
        segments: [MetroTrackSegment],
        stations: [FullMapStation]
    ) -> [MetroLineTrackSection] {
        guard !segments.isEmpty else { return [] }

        var lineAdj: [Int: [(to: Int, seg: MetroTrackSegment)]] = [:]
        for seg in segments {
            lineAdj[seg.fromID, default: []].append((seg.toID, seg))
            lineAdj[seg.toID, default: []].append((seg.fromID, seg))
        }

        let endpoints = lineAdj.filter { $0.value.count == 1 }.map(\.key)
        let forks = lineAdj.filter { $0.value.count >= 3 }.map(\.key)

        func nameOf(_ id: Int) -> String {
            (id >= 0 && id < stations.count) ? stations[id].name : ""
        }

        if endpoints.isEmpty {
            let start = line.stationIDs.first ?? segments[0].fromID
            var orderedStations: [Int] = [start]
            var orderedSegs: [MetroTrackSegment] = []
            var usedKeys: Set<String> = []
            var cur = start

            while usedKeys.count < segments.count {
                let candidates = (lineAdj[cur] ?? []).filter { !usedKeys.contains($0.seg.key) }
                let chosen: (to: Int, seg: MetroTrackSegment)?
                if orderedSegs.isEmpty, line.stationIDs.count > 1 {
                    let preferredNext = line.stationIDs[1]
                    chosen = candidates.first(where: { $0.to == preferredNext }) ?? candidates.first
                } else {
                    chosen = candidates.first
                }
                guard let next = chosen else { break }
                usedKeys.insert(next.seg.key)
                orderedSegs.append(next.seg)
                if next.to != start {
                    orderedStations.append(next.to)
                }
                cur = next.to
            }

            return [
                MetroLineTrackSection(
                    id: "full-\(line.id)-loop",
                    title: "环线（共 \(orderedSegs.count) 段）",
                    isBranch: false,
                    isLoop: true,
                    stationIDs: orderedStations,
                    segments: orderedSegs
                )
            ]
        }

        func traceLeg(from start: Int, firstStep: (to: Int, seg: MetroTrackSegment), stopAt: Set<Int>) -> (nodes: [Int], segs: [MetroTrackSegment]) {
            var nodes = [start, firstStep.to]
            var segs = [firstStep.seg]
            var prev = start
            var cur = firstStep.to
            while !stopAt.contains(cur) {
                let nexts = (lineAdj[cur] ?? []).filter { $0.to != prev }
                guard nexts.count == 1, let next = nexts.first else { break }
                nodes.append(next.to)
                segs.append(next.seg)
                prev = cur
                cur = next.to
            }
            return (nodes, segs)
        }

        if let fork = forks.first {
            let legs = (lineAdj[fork] ?? []).map { step in
                traceLeg(from: fork, firstStep: step, stopAt: [fork])
            }.sorted { $0.segs.count > $1.segs.count }

            if legs.count >= 2 {
                let legA = legs[0]
                let legB = legs[1]
                let mainNodes = Array(legA.nodes.reversed()) + Array(legB.nodes.dropFirst())
                let mainSegs = Array(legA.segs.reversed()) + legB.segs
                let mainTitle = "主线 · \(nameOf(mainNodes.first ?? fork)) ↔ \(nameOf(mainNodes.last ?? fork))"

                var sections: [MetroLineTrackSection] = [
                    MetroLineTrackSection(
                        id: "full-\(line.id)-main",
                        title: mainTitle,
                        isBranch: false,
                        isLoop: false,
                        stationIDs: mainNodes,
                        segments: mainSegs
                    )
                ]

                for (idx, branch) in legs.dropFirst(2).enumerated() {
                    let endName = nameOf(branch.nodes.last ?? fork)
                    sections.append(
                        MetroLineTrackSection(
                            id: "full-\(line.id)-branch-\(idx)",
                            title: "支线 · \(nameOf(fork)) → \(endName)",
                            isBranch: true,
                            isLoop: false,
                            stationIDs: branch.nodes,
                            segments: branch.segs
                        )
                    )
                }
                return sections
            }
        }

        let preferredStart = line.stationIDs.first.flatMap { endpoints.contains($0) ? $0 : nil } ?? endpoints[0]
        guard let firstStep = lineAdj[preferredStart]?.first else { return [] }
        let traced = traceLeg(from: preferredStart, firstStep: firstStep, stopAt: [])
        let title = "\(nameOf(traced.nodes.first ?? preferredStart)) ↔ \(nameOf(traced.nodes.last ?? preferredStart))"
        return [
            MetroLineTrackSection(
                id: "full-\(line.id)-linear",
                title: title,
                isBranch: false,
                isLoop: false,
                stationIDs: traced.nodes,
                segments: traced.segs
            )
        ]
    }
}

extension Color {
    init(metroHex hexString: String) {
        let cleaned = hexString.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: 1.0)
    }
}
