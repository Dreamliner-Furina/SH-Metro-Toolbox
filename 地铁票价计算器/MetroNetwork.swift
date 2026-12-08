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

final class MetroNetwork: Sendable {
    static let shared = MetroNetwork()

    struct Edge: Sendable {
        let to: Int
        let distanceKm: Double
        let lineID: Int
    }

    let lines: [MetroLineInfo]
    let stations: [MetroStation]
    private let adjacency: [[Edge]]
    private let nameIndex: [String: Int]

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

                init(from decoder: Decoder) throws {
                    var c = try decoder.unkeyedContainer()
                    u = try c.decode(Int.self)
                    v = try c.decode(Int.self)
                    dist = try c.decode(Double.self)
                    lineID = try c.decode(Int.self)
                }
            }
        }

        guard let url = Bundle.main.url(forResource: "shmetro_compact", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let raw = try? JSONDecoder().decode(RawNetwork.self, from: data) else {
            self.lines = []
            self.stations = []
            self.adjacency = []
            self.nameIndex = [:]
            return
        }

        self.lines = raw.lines.enumerated().map { idx, item in
            MetroLineInfo(
                id: idx,
                name: item.name,
                shortName: item.name.replacingOccurrences(of: "号线", with: ""),
                hexColor: item.color,
                stationIDs: item.stationIDs
            )
        }

        self.stations = raw.stations.enumerated().map { idx, item in
            MetroStation(
                id: idx,
                name: item.name,
                fullPinyin: item.fullPinyin,
                initials: item.initials,
                lineIDs: item.lineIDs
            )
        }

        var map: [String: Int] = [:]
        map.reserveCapacity(raw.stations.count)
        for (idx, st) in raw.stations.enumerated() {
            map[st.name] = idx
        }
        self.nameIndex = map

        var adj = Array(repeating: [Edge](), count: raw.stations.count)
        for edge in raw.edges {
            if edge.u >= 0 && edge.u < adj.count && edge.v >= 0 && edge.v < adj.count {
                adj[edge.u].append(Edge(to: edge.v, distanceKm: edge.dist, lineID: edge.lineID))
                adj[edge.v].append(Edge(to: edge.u, distanceKm: edge.dist, lineID: edge.lineID))
            }
        }
        self.adjacency = adj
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
