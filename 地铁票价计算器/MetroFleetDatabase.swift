import Foundation
import SwiftUI

// MARK: - Active Shanghai Rail Transit Rolling Stock Model & Fleet Number Database

struct MetroTrainSeries: Identifiable, Hashable, Sendable {
    let id: String // e.g. "11A01"
    let modelCode: String
    let legacyCode: String?
    let lineName: String
    let lineHexColor: String
    let formation: String // e.g. "6节A型 (4M2T)"
    let manufacturer: String
    let introYear: String
    let maxSpeedKmh: Int
    let features: String
    let trainNumbers: [String]
    let rangeLabel: String

    var lineColor: Color { Color(metroHex: lineHexColor) }

    var usesDarkForeground: Bool {
        let upper = lineHexColor.uppercased()
        return upper == "#FCD600" || upper == "#DAC17D" || upper == "#98D1C0"
    }

    /// Bundled PNG asset base name inside `TrainHeads/` (nil when no dedicated head drawing exists).
    var headAssetName: String? {
        MetroFleetDatabase.trainHeadAssetName(seriesID: id, modelCode: modelCode, trainNumber: nil)
    }
}

struct TrainLookupMatch: Identifiable, Hashable, Sendable {
    let trainNumber: String
    let series: MetroTrainSeries
    var matchedCarriageNumber: String? = nil
    var id: String { "\(series.id)-\(trainNumber)" }

    var headAssetName: String? {
        MetroFleetDatabase.trainHeadAssetName(
            seriesID: series.id,
            modelCode: series.modelCode,
            trainNumber: trainNumber
        )
    }
}

final class MetroFleetDatabase: Sendable {
    static let shared = MetroFleetDatabase()

    let allSeries: [MetroTrainSeries]
    let lineNamesOrdered: [String]
    let seriesByLine: [String: [MetroTrainSeries]]
    private let exactLookup: [String: TrainLookupMatch]
    private let aliasLookup: [String: TrainLookupMatch]

    var totalTrainCount: Int {
        allSeries.reduce(0) { $0 + $1.trainNumbers.count }
    }

    private init() {
        func rangeNums(prefix: String, from start: Int, to end: Int, digits: Int, skipping: Set<Int> = []) -> [String] {
            guard start <= end else { return [] }
            return (start...end).compactMap { n in
                guard !skipping.contains(n) else { return nil }
                return prefix + String(format: "%0*d", digits, n)
            }
        }

        // Only currently active / in-service rolling stock across Shanghai Rail Transit
        let built: [MetroTrainSeries] = [
            // MARK: 1号线 (01A01 已退役，不再收录)
            MetroTrainSeries(
                id: "01A02", modelCode: "01A02", legacyCode: "DC01C",
                lineName: "1号线", lineHexColor: "#E3002A", formation: "8节A型 (6M2T)",
                manufacturer: "南车株洲电力机车（重组改造）", introYear: "2008", maxSpeedKmh: 80,
                features: "8节编组交流传动A型列车，经翻新改造持续在役",
                trainNumbers: ["0111", "0112", "0113", "0115", "0116"],
                rangeLabel: "0111–0113, 0115–0116"
            ),
            MetroTrainSeries(
                id: "01A03", modelCode: "01A03", legacyCode: "AC01A/C",
                lineName: "1号线", lineHexColor: "#E3002A", formation: "8节A型 (6M2T)",
                manufacturer: "Adtranz / 西门子（株机扩编）", introYear: "1998", maxSpeedKmh: 80,
                features: "1号线首批交流传动列车扩编改造，已陆续升级电动门",
                trainNumbers: rangeNums(prefix: "01", from: 17, to: 25, digits: 2),
                rangeLabel: "0117–0125"
            ),
            MetroTrainSeries(
                id: "01A04", modelCode: "01A04", legacyCode: "AC01B",
                lineName: "1号线", lineHexColor: "#E3002A", formation: "8节A型 (6M2T)",
                manufacturer: "南车株洲电力机车", introYear: "2008", maxSpeedKmh: 80,
                features: "国产化制动与牵引系统，8节A型大运量编组",
                trainNumbers: rangeNums(prefix: "01", from: 26, to: 37, digits: 2),
                rangeLabel: "0126–0137"
            ),
            MetroTrainSeries(
                id: "01A05", modelCode: "01A05", legacyCode: "AC06",
                lineName: "1号线", lineHexColor: "#E3002A", formation: "8节A型 (6M2T)",
                manufacturer: "南车浦镇 / 上海阿尔斯通", introYear: "2006", maxSpeedKmh: 80,
                features: "1号线主力8节A型编组列车",
                trainNumbers: rangeNums(prefix: "01", from: 40, to: 55, digits: 2),
                rangeLabel: "0140–0155"
            ),
            MetroTrainSeries(
                id: "01A06", modelCode: "01A06", legacyCode: nil,
                lineName: "1号线", lineHexColor: "#E3002A", formation: "8节A型 (6M2T)",
                manufacturer: "中车株洲电力机车", introYear: "2016", maxSpeedKmh: 80,
                features: "搭载LCU无触点逻辑控制单元的增购列车",
                trainNumbers: rangeNums(prefix: "01", from: 56, to: 66, digits: 2),
                rangeLabel: "0156–0166"
            ),
            MetroTrainSeries(
                id: "01A07", modelCode: "01A07", legacyCode: nil,
                lineName: "1号线", lineHexColor: "#E3002A", formation: "8节A型 (6M2T)",
                manufacturer: "中车株洲电力机车", introYear: "2018", maxSpeedKmh: 80,
                features: "配备LCD动态线路图与部分车厢USB充电接口",
                trainNumbers: rangeNums(prefix: "01", from: 67, to: 86, digits: 3),
                rangeLabel: "01067–01086"
            ),

            // MARK: 2号线
            MetroTrainSeries(
                id: "02A01", modelCode: "02A01", legacyCode: "AC02",
                lineName: "2号线", lineHexColor: "#86B81C", formation: "8节A型 (6M2T)",
                manufacturer: "Adtranz / 西门子（株机扩编）", introYear: "1999", maxSpeedKmh: 80,
                features: "白底浅绿腰带涂装，已完成电动内藏门与CBTC信号改造",
                trainNumbers: rangeNums(prefix: "02", from: 1, to: 16, digits: 2),
                rangeLabel: "0201–0216"
            ),
            MetroTrainSeries(
                id: "02A02", modelCode: "02A02", legacyCode: "AC08",
                lineName: "2号线", lineHexColor: "#86B81C", formation: "8节A型 (6M2T)",
                manufacturer: "上海阿尔斯通 / 南车浦镇", introYear: "2007", maxSpeedKmh: 80,
                features: "Alstom Metropolis平台，采用外置滑轨门设计",
                trainNumbers: rangeNums(prefix: "02", from: 33, to: 53, digits: 2),
                rangeLabel: "0233–0253"
            ),
            MetroTrainSeries(
                id: "02A03", modelCode: "02A03", legacyCode: "AC17a",
                lineName: "2号线", lineHexColor: "#86B81C", formation: "8节A型 (6M2T)",
                manufacturer: "南京浦镇 / 上海阿尔斯通", introYear: "2009", maxSpeedKmh: 80,
                features: "2号线东西延伸主力8节A型编组列车",
                trainNumbers: rangeNums(prefix: "02", from: 54, to: 69, digits: 2),
                rangeLabel: "0254–0269"
            ),
            MetroTrainSeries(
                id: "02A04", modelCode: "02A04", legacyCode: "AC17b",
                lineName: "2号线", lineHexColor: "#86B81C", formation: "8节A型 (6M2T)",
                manufacturer: "南京浦镇 / 上海阿尔斯通", introYear: "2010", maxSpeedKmh: 80,
                features: "原东延伸4编组列车，现已全部扩编为8A贯通运行",
                trainNumbers: rangeNums(prefix: "02", from: 70, to: 85, digits: 2),
                rangeLabel: "0270–0285"
            ),
            MetroTrainSeries(
                id: "02A05", modelCode: "02A05", legacyCode: nil,
                lineName: "2号线", lineHexColor: "#86B81C", formation: "8节A型 (6M2T)",
                manufacturer: "中车株洲电力机车", introYear: "2019", maxSpeedKmh: 80,
                features: "金属灰涂装配绿色腰带，2号线主力增购8A列车",
                trainNumbers: rangeNums(prefix: "02", from: 86, to: 116, digits: 3),
                rangeLabel: "02086–02116"
            ),

            // MARK: 3号线
            MetroTrainSeries(
                id: "03A01", modelCode: "03A01", legacyCode: "AC03",
                lineName: "3号线", lineHexColor: "#FCD600", formation: "6节A型 (4M2T)",
                manufacturer: "法国阿尔斯通 / 南车浦镇", introYear: "2000", maxSpeedKmh: 80,
                features: "3号线开通首批6节A型列车，车身带黄色线路标识",
                trainNumbers: rangeNums(prefix: "03", from: 1, to: 28, digits: 2),
                rangeLabel: "0301–0328"
            ),
            MetroTrainSeries(
                id: "03A02", modelCode: "03A02", legacyCode: "DKZ58",
                lineName: "3号线", lineHexColor: "#FCD600", formation: "6节A型 (4M2T)",
                manufacturer: "中车长春轨道客车", introYear: "2015", maxSpeedKmh: 80,
                features: "黄紫双色腰带涂装，支持与4号线跨线共用调配",
                trainNumbers: rangeNums(prefix: "03", from: 29, to: 49, digits: 2),
                rangeLabel: "0329–0349"
            ),

            // MARK: 4号线
            MetroTrainSeries(
                id: "04A01", modelCode: "04A01", legacyCode: "AC05",
                lineName: "4号线", lineHexColor: "#5A2B8D", formation: "6节A型 (4M2T)",
                manufacturer: "西门子 / 南车株洲电力机车", introYear: "2005", maxSpeedKmh: 80,
                features: "4号线环线主力6节A型列车，白底深紫腰带",
                trainNumbers: rangeNums(prefix: "04", from: 1, to: 28, digits: 2),
                rangeLabel: "0401–0428"
            ),
            MetroTrainSeries(
                id: "04A02", modelCode: "04A02", legacyCode: "DKZ58",
                lineName: "4号线", lineHexColor: "#5A2B8D", formation: "6节A型 (4M2T)",
                manufacturer: "中车长春轨道客车", introYear: "2015", maxSpeedKmh: 80,
                features: "3/4号线共用增能车型，黄紫双色腰带",
                trainNumbers: rangeNums(prefix: "04", from: 29, to: 55, digits: 2),
                rangeLabel: "0429–0455"
            ),

            // MARK: 5号线
            MetroTrainSeries(
                id: "05C01", modelCode: "05C01", legacyCode: "AC11",
                lineName: "5号线", lineHexColor: "#96499A", formation: "4节C型 (2M2T)",
                manufacturer: "上海阿尔斯通", introYear: "2003", maxSpeedKmh: 80,
                features: "4节编组C型车（车厢独立），主要担当东川路–闵行开发区支线",
                trainNumbers: rangeNums(prefix: "05", from: 1, to: 18, digits: 2, skipping: [14]),
                rangeLabel: "0501–0513, 0515–0518"
            ),
            MetroTrainSeries(
                id: "05C02", modelCode: "05C02", legacyCode: "CCD5001",
                lineName: "5号线", lineHexColor: "#96499A", formation: "6节C型 (4M2T)",
                manufacturer: "中车长春轨道客车", introYear: "2018", maxSpeedKmh: 80,
                features: "5号线南延伸6节全贯通C型主力列车",
                trainNumbers: rangeNums(prefix: "05", from: 19, to: 51, digits: 2),
                rangeLabel: "0519–0551"
            ),

            // MARK: 6号线
            MetroTrainSeries(
                id: "06C01", modelCode: "06C01", legacyCode: "AC12",
                lineName: "6号线", lineHexColor: "#F0087D", formation: "4节C型 (2M2T)",
                manufacturer: "上海阿尔斯通", introYear: "2007", maxSpeedKmh: 80,
                features: "6号线首批4节贯通C型车（无0604/0614编号）",
                trainNumbers: rangeNums(prefix: "06", from: 1, to: 23, digits: 2, skipping: [4, 14]),
                rangeLabel: "0601–0623 (跳04/14)"
            ),
            MetroTrainSeries(
                id: "06C02", modelCode: "06C02", legacyCode: "AC14A / DKZ20",
                lineName: "6号线", lineHexColor: "#F0087D", formation: "4节C型 (2M2T)",
                manufacturer: "长春轨道客车", introYear: "2009", maxSpeedKmh: 80,
                features: "采用日立牵引系统的第一批增购4节C型列车",
                trainNumbers: rangeNums(prefix: "06", from: 25, to: 36, digits: 2, skipping: [34]),
                rangeLabel: "0625–0636 (跳34)"
            ),
            MetroTrainSeries(
                id: "06C03", modelCode: "06C03", legacyCode: "AC14B / DKZ44",
                lineName: "6号线", lineHexColor: "#F0087D", formation: "4节C型 (2M2T)",
                manufacturer: "长春轨道客车", introYear: "2012", maxSpeedKmh: 80,
                features: "车头配备LED电子目的地显示屏的4C增购列车",
                trainNumbers: rangeNums(prefix: "06", from: 37, to: 56, digits: 2, skipping: [44, 54]),
                rangeLabel: "0637–0656 (跳44/54)"
            ),
            MetroTrainSeries(
                id: "06C04", modelCode: "06C04", legacyCode: "CCD5010",
                lineName: "6号线", lineHexColor: "#F0087D", formation: "4节C型 (2M2T)",
                manufacturer: "中车长春轨道客车", introYear: "2019", maxSpeedKmh: 80,
                features: "6号线最新批次增能4C列车，车内配备LCD动态线路图",
                trainNumbers: rangeNums(prefix: "06", from: 57, to: 82, digits: 3),
                rangeLabel: "06057–06082"
            ),

            // MARK: 7号线
            MetroTrainSeries(
                id: "07A01", modelCode: "07A01", legacyCode: "AC10",
                lineName: "7号线", lineHexColor: "#EE782E", formation: "6节A型 (4M2T)",
                manufacturer: "长客庞巴迪", introYear: "2009", maxSpeedKmh: 80,
                features: "7号线一期主力车型，Movia平台电动内藏门",
                trainNumbers: rangeNums(prefix: "07", from: 1, to: 42, digits: 2),
                rangeLabel: "0701–0742"
            ),
            MetroTrainSeries(
                id: "07A02", modelCode: "07A02", legacyCode: "DKZ100",
                lineName: "7号线", lineHexColor: "#EE782E", formation: "6节A型 (4M2T)",
                manufacturer: "中车长春轨道客车", introYear: "2016", maxSpeedKmh: 80,
                features: "7号线增能批次6节A型列车（0743搭载弓网检测设备）",
                trainNumbers: rangeNums(prefix: "07", from: 43, to: 72, digits: 2),
                rangeLabel: "0743–0772"
            ),
            MetroTrainSeries(
                id: "07A03", modelCode: "07A03", legacyCode: "CCD5030",
                lineName: "7号线", lineHexColor: "#EE782E", formation: "6节A型 (4M2T)",
                manufacturer: "中车长春轨道客车", introYear: "2019", maxSpeedKmh: 80,
                features: "7号线最新批次增购6A列车",
                trainNumbers: rangeNums(prefix: "07", from: 73, to: 79, digits: 3),
                rangeLabel: "07073–07079"
            ),

            // MARK: 8号线
            MetroTrainSeries(
                id: "08C01", modelCode: "08C01", legacyCode: "AC07",
                lineName: "8号线", lineHexColor: "#01A2E2", formation: "6节C型 (4M2T)",
                manufacturer: "阿尔斯通 / 南京浦镇", introYear: "2007", maxSpeedKmh: 80,
                features: "8号线一期开通首批6节C型列车",
                trainNumbers: rangeNums(prefix: "08", from: 1, to: 28, digits: 2),
                rangeLabel: "0801–0828"
            ),
            MetroTrainSeries(
                id: "08C02", modelCode: "08C02", legacyCode: "AC15A / DKZ21",
                lineName: "8号线", lineHexColor: "#01A2E2", formation: "7节C型 (5M2T)",
                manufacturer: "长春轨道客车", introYear: "2009", maxSpeedKmh: 80,
                features: "7节编组C型大运量增购列车",
                trainNumbers: rangeNums(prefix: "08", from: 29, to: 46, digits: 2),
                rangeLabel: "0829–0846"
            ),
            MetroTrainSeries(
                id: "08C03", modelCode: "08C03", legacyCode: "AC15B / DKZ39",
                lineName: "8号线", lineHexColor: "#01A2E2", formation: "7节C型 (5M2T)",
                manufacturer: "长春轨道客车", introYear: "2011", maxSpeedKmh: 80,
                features: "7节C型编组，配备LED动态线路显示",
                trainNumbers: rangeNums(prefix: "08", from: 47, to: 66, digits: 2),
                rangeLabel: "0847–0866"
            ),
            MetroTrainSeries(
                id: "08C04", modelCode: "08C04", legacyCode: "CCD5010",
                lineName: "8号线", lineHexColor: "#01A2E2", formation: "7节C型 (5M2T)",
                manufacturer: "中车长春轨道客车", introYear: "2019", maxSpeedKmh: 80,
                features: "8号线最新批次7节C型增购列车",
                trainNumbers: rangeNums(prefix: "08", from: 67, to: 90, digits: 3),
                rangeLabel: "08067–08090"
            ),

            // MARK: 9号线
            MetroTrainSeries(
                id: "09A01", modelCode: "09A01", legacyCode: "AC04",
                lineName: "9号线", lineHexColor: "#69C7F4", formation: "6节A型 (4M2T)",
                manufacturer: "长客庞巴迪", introYear: "2004", maxSpeedKmh: 80,
                features: "原1号线调拨至9号线，上海地铁唯一的鼓型车体结构",
                trainNumbers: rangeNums(prefix: "09", from: 1, to: 10, digits: 2),
                rangeLabel: "0901–0910"
            ),
            MetroTrainSeries(
                id: "09A02", modelCode: "09A02", legacyCode: "AC09A",
                lineName: "9号线", lineHexColor: "#69C7F4", formation: "6节A型 (4M2T)",
                manufacturer: "长客庞巴迪", introYear: "2009", maxSpeedKmh: 80,
                features: "9号线大批量主力6节A型编组列车",
                trainNumbers: rangeNums(prefix: "09", from: 11, to: 51, digits: 2),
                rangeLabel: "0911–0951"
            ),
            MetroTrainSeries(
                id: "09A03", modelCode: "09A03", legacyCode: "DKZ87",
                lineName: "9号线", lineHexColor: "#69C7F4", formation: "6节A型 (4M2T)",
                manufacturer: "中车长春轨道客车", introYear: "2015", maxSpeedKmh: 80,
                features: "9号线三期东延伸配套增购6A列车",
                trainNumbers: rangeNums(prefix: "09", from: 52, to: 88, digits: 2),
                rangeLabel: "0952–0988"
            ),
            MetroTrainSeries(
                id: "09A04", modelCode: "09A04", legacyCode: "CCD5018",
                lineName: "9号线", lineHexColor: "#69C7F4", formation: "6节A型 (4M2T)",
                manufacturer: "中车长春轨道客车", introYear: "2018", maxSpeedKmh: 80,
                features: "9号线最新批次增能6A列车",
                trainNumbers: rangeNums(prefix: "09", from: 89, to: 105, digits: 3),
                rangeLabel: "09089–09105"
            ),

            // MARK: 10号线
            MetroTrainSeries(
                id: "10A01", modelCode: "10A01", legacyCode: "AC13",
                lineName: "10号线", lineHexColor: "#C6AFD4", formation: "6节A型 (4M2T)",
                manufacturer: "南车浦镇 / 上海阿尔斯通", introYear: "2010", maxSpeedKmh: 80,
                features: "上海首条GoA4全自动无人驾驶线路初代主力列车",
                trainNumbers: rangeNums(prefix: "10", from: 1, to: 41, digits: 2),
                rangeLabel: "1001–1041"
            ),
            MetroTrainSeries(
                id: "10A02", modelCode: "10A02", legacyCode: nil,
                lineName: "10号线", lineHexColor: "#C6AFD4", formation: "6节A型 (4M2T)",
                manufacturer: "中车浦镇 / 上海阿尔斯通", introYear: "2019", maxSpeedKmh: 80,
                features: "10号线二期增购GoA4全自动无人驾驶列车",
                trainNumbers: rangeNums(prefix: "10", from: 42, to: 67, digits: 3),
                rangeLabel: "10042–10067"
            ),

            // MARK: 11号线
            MetroTrainSeries(
                id: "11A01", modelCode: "11A01", legacyCode: "AC16",
                lineName: "11号线", lineHexColor: "#871C2A", formation: "6节A型 (4M2T)",
                manufacturer: "南车株洲电力机车", introYear: "2009", maxSpeedKmh: 100,
                features: "11号线一期主力6A列车，最高运行速度100km/h",
                trainNumbers: rangeNums(prefix: "11", from: 1, to: 66, digits: 2),
                rangeLabel: "1101–1166"
            ),
            MetroTrainSeries(
                id: "11A02", modelCode: "11A02", legacyCode: nil,
                lineName: "11号线", lineHexColor: "#871C2A", formation: "6节A型 (4M2T)",
                manufacturer: "北车长春轨道客车", introYear: "2016", maxSpeedKmh: 100,
                features: "11号线昆山花桥段配套增购6A列车",
                trainNumbers: rangeNums(prefix: "11", from: 67, to: 72, digits: 2),
                rangeLabel: "1167–1172"
            ),
            MetroTrainSeries(
                id: "11A03", modelCode: "11A03", legacyCode: nil,
                lineName: "11号线", lineHexColor: "#871C2A", formation: "6节A型 (4M2T)",
                manufacturer: "中车株洲电力机车", introYear: "2016", maxSpeedKmh: 100,
                features: "迪士尼段配套增购，升级LED照明与时代电气牵引系统",
                trainNumbers: rangeNums(prefix: "11", from: 73, to: 82, digits: 2),
                rangeLabel: "1173–1182"
            ),

            // MARK: 12号线
            MetroTrainSeries(
                id: "12A01", modelCode: "12A01", legacyCode: "AC09B",
                lineName: "12号线", lineHexColor: "#007A61", formation: "6节A型 (4M2T)",
                manufacturer: "长客庞巴迪", introYear: "2013", maxSpeedKmh: 80,
                features: "12号线一期开通主力6节A型列车",
                trainNumbers: rangeNums(prefix: "12", from: 1, to: 41, digits: 2),
                rangeLabel: "1201–1241"
            ),
            MetroTrainSeries(
                id: "12A02", modelCode: "12A02", legacyCode: nil,
                lineName: "12号线", lineHexColor: "#007A61", formation: "6节A型 (4M2T)",
                manufacturer: "中车长春轨道客车", introYear: "2018", maxSpeedKmh: 80,
                features: "12号线第一批增能列车，配备LCD动态显示屏",
                trainNumbers: rangeNums(prefix: "12", from: 42, to: 56, digits: 2),
                rangeLabel: "1242–1256"
            ),
            MetroTrainSeries(
                id: "12A03", modelCode: "12A03", legacyCode: nil,
                lineName: "12号线", lineHexColor: "#007A61", formation: "6节A型 (4M2T)",
                manufacturer: "中车长春轨道客车", introYear: "2020", maxSpeedKmh: 80,
                features: "车厢配备隐蔽式USB充电接口",
                trainNumbers: rangeNums(prefix: "12", from: 57, to: 75, digits: 3),
                rangeLabel: "12057–12075"
            ),

            // MARK: 13号线
            MetroTrainSeries(
                id: "13A01", modelCode: "13A01", legacyCode: "AC18",
                lineName: "13号线", lineHexColor: "#EB81B9", formation: "6节A型 (4M2T)",
                manufacturer: "南车南京浦镇车辆", introYear: "2012", maxSpeedKmh: 80,
                features: "13号线一期开通主力6节A型列车",
                trainNumbers: rangeNums(prefix: "13", from: 1, to: 24, digits: 2),
                rangeLabel: "1301–1324"
            ),
            MetroTrainSeries(
                id: "13A02", modelCode: "13A02", legacyCode: nil,
                lineName: "13号线", lineHexColor: "#EB81B9", formation: "6节A型 (4M2T)",
                manufacturer: "中车南京浦镇车辆", introYear: "2017", maxSpeedKmh: 80,
                features: "13号线二/三期大批量增购6A列车",
                trainNumbers: rangeNums(prefix: "13", from: 25, to: 62, digits: 2),
                rangeLabel: "1325–1362"
            ),

            // MARK: 14号线
            MetroTrainSeries(
                id: "14A01", modelCode: "14A01", legacyCode: nil,
                lineName: "14号线", lineHexColor: "#818530", formation: "8节A型 (6M2T)",
                manufacturer: "中车南京浦镇车辆", introYear: "2021", maxSpeedKmh: 80,
                features: "上海首条全线8节A型编组GoA4全自动无人驾驶列车",
                trainNumbers: rangeNums(prefix: "14", from: 1, to: 49, digits: 3),
                rangeLabel: "14001–14049"
            ),

            // MARK: 15号线
            MetroTrainSeries(
                id: "15A01", modelCode: "15A01", legacyCode: "CCD5026",
                lineName: "15号线", lineHexColor: "#DAC17D", formation: "6节A型 (4M2T)",
                manufacturer: "中车长春轨道客车 / 阿尔斯通", introYear: "2021", maxSpeedKmh: 80,
                features: "GoA4全自动无人驾驶6节A型列车",
                trainNumbers: rangeNums(prefix: "15", from: 1, to: 54, digits: 3),
                rangeLabel: "15001–15054"
            ),

            // MARK: 16号线
            MetroTrainSeries(
                id: "16A01", modelCode: "16A01", legacyCode: "AC19",
                lineName: "16号线", lineHexColor: "#98D1C0", formation: "3节/6节重联A型",
                manufacturer: "南车株洲电力机车", introYear: "2013", maxSpeedKmh: 120,
                features: "第三轨供电120km/h快线，支持大站车与直达车交路",
                trainNumbers: rangeNums(prefix: "16", from: 1, to: 46, digits: 2),
                rangeLabel: "1601–1646"
            ),
            MetroTrainSeries(
                id: "16A02", modelCode: "16A02", legacyCode: nil,
                lineName: "16号线", lineHexColor: "#98D1C0", formation: "6节A型全贯通",
                manufacturer: "中车株洲电力机车", introYear: "2020", maxSpeedKmh: 120,
                features: "6节全贯通纵排大载客布局，适配临港高峰大客流",
                trainNumbers: rangeNums(prefix: "16", from: 47, to: 61, digits: 3),
                rangeLabel: "16047–16061"
            ),

            // MARK: 17号线
            MetroTrainSeries(
                id: "17A01", modelCode: "17A01", legacyCode: nil,
                lineName: "17号线", lineHexColor: "#B85A4E", formation: "6节A型 (4M2T)",
                manufacturer: "中车长春轨道客车", introYear: "2017", maxSpeedKmh: 100,
                features: "青浦快线第三轨供电，最高设计时速100km/h",
                trainNumbers: rangeNums(prefix: "17", from: 1, to: 28, digits: 2),
                rangeLabel: "1701–1728"
            ),
            MetroTrainSeries(
                id: "17A02", modelCode: "17A02", legacyCode: nil,
                lineName: "17号线", lineHexColor: "#B85A4E", formation: "6节A型 (4M2T)",
                manufacturer: "中车长春轨道客车", introYear: "2024", maxSpeedKmh: 100,
                features: "西岑延伸段配套增购智能列车",
                trainNumbers: rangeNums(prefix: "17", from: 29, to: 38, digits: 3),
                rangeLabel: "17029–17038"
            ),

            // MARK: 18号线
            MetroTrainSeries(
                id: "18A01", modelCode: "18A01", legacyCode: nil,
                lineName: "18号线", lineHexColor: "#D0970A", formation: "6节A型 (4M2T)",
                manufacturer: "中车株洲电力机车", introYear: "2020", maxSpeedKmh: 90,
                features: "GoA4全自动无人驾驶，配备木纹内饰及无线/USB充电",
                trainNumbers: rangeNums(prefix: "18", from: 1, to: 50, digits: 3),
                rangeLabel: "18001–18050"
            ),
            MetroTrainSeries(
                id: "18A02", modelCode: "18A02", legacyCode: nil,
                lineName: "18号线", lineHexColor: "#D0970A", formation: "6节A型 (4M2T)",
                manufacturer: "中车株洲电力机车", introYear: "2025", maxSpeedKmh: 90,
                features: "18号线二期增购GoA4无人驾驶列车",
                trainNumbers: rangeNums(prefix: "18", from: 51, to: 62, digits: 3),
                rangeLabel: "18051–18062"
            ),

            // MARK: 22号线（崇明线）
            MetroTrainSeries(
                id: "22A01", modelCode: "22A01", legacyCode: "市域A型",
                lineName: "22号线", lineHexColor: "#5B2E7A", formation: "3节/6节灵活编组",
                manufacturer: "中车南京浦镇车辆", introYear: "2026", maxSpeedKmh: 120,
                features: "崇明线GoA4全自动快线，支持正线灵活重联",
                trainNumbers: rangeNums(prefix: "22", from: 1, to: 24, digits: 3),
                rangeLabel: "22001–22024"
            ),

            // MARK: 浦江线
            MetroTrainSeries(
                id: "APM300", modelCode: "APM300", legacyCode: "Innovia APM",
                lineName: "浦江线", lineHexColor: "#B5B5B6", formation: "4节全动车无司机室",
                manufacturer: "中车浦镇庞巴迪", introYear: "2018", maxSpeedKmh: 80,
                features: "全自动无人驾驶胶轮捷运系统",
                trainNumbers: rangeNums(prefix: "T01", from: 1, to: 11, digits: 2),
                rangeLabel: "T0101–T0111"
            ),

            // MARK: 磁浮线
            MetroTrainSeries(
                id: "TR-08", modelCode: "TR-08", legacyCode: "Transrapid SMT",
                lineName: "磁浮线", lineHexColor: "#008B9A", formation: "4/5节常导磁浮编组",
                manufacturer: "西门子 / 蒂森克虏伯 / 中车四方", introYear: "2002", maxSpeedKmh: 431,
                features: "商业运营常导高速磁浮列车，运营最高时速300–431km/h",
                trainNumbers: ["SMT-01", "SMT-02", "SMT-03", "SMT-04"],
                rangeLabel: "SMT-01–SMT-04"
            ),

            // MARK: 机场联络线（市域机场线）
            MetroTrainSeries(
                id: "CCD2031-4", modelCode: "CCD2031 (4编)", legacyCode: "市域C型",
                lineName: "机场联络线", lineHexColor: "#6D7682", formation: "4节市域C型 (可重联)",
                manufacturer: "中车长春轨道客车", introYear: "2024", maxSpeedKmh: 160,
                features: "虹桥–浦东双机场市域快线，支持4+4重联运行",
                trainNumbers: rangeNums(prefix: "JC4", from: 1, to: 14, digits: 3),
                rangeLabel: "JC4001–JC4014"
            ),
            MetroTrainSeries(
                id: "CCD2031-8", modelCode: "CCD2031 (8编)", legacyCode: "市域C型",
                lineName: "机场联络线", lineHexColor: "#6D7682", formation: "8节市域C型 (4M4T)",
                manufacturer: "中车长春轨道客车", introYear: "2024", maxSpeedKmh: 160,
                features: "8节大编组市域动车组，最高运行时速160km/h",
                trainNumbers: rangeNums(prefix: "JC8", from: 1, to: 7, digits: 3),
                rangeLabel: "JC8001–JC8007"
            ),

            // MARK: 南汇线（南汇支线）
            MetroTrainSeries(
                id: "NH-C", modelCode: "市域C型 (南汇)", legacyCode: nil,
                lineName: "南汇线", lineHexColor: "#6D7682", formation: "4节市域C型",
                manufacturer: "中车长春轨道客车", introYear: "2026", maxSpeedKmh: 160,
                features: "浦东机场直连临港滴水湖，160km/h市域快线",
                trainNumbers: rangeNums(prefix: "NH4", from: 1, to: 12, digits: 3),
                rangeLabel: "NH4001–NH4012"
            ),

            // MARK: 金山铁路 (在役主力 CRH6A)
            MetroTrainSeries(
                id: "CRH6A", modelCode: "CRH6A", legacyCode: nil,
                lineName: "金山铁路", lineHexColor: "#5A6068", formation: "8节市域动车组",
                manufacturer: "中车青岛四方", introYear: "2017", maxSpeedKmh: 160,
                features: "单侧三开门快起快停，上海南站–金山卫主力在役车型",
                trainNumbers: rangeNums(prefix: "CRH6A-", from: 420, to: 435, digits: 4),
                rangeLabel: "CRH6A-0420–0435"
            ),
        ]

        self.allSeries = built

        var orderedLines: [String] = []
        var grouped: [String: [MetroTrainSeries]] = [:]
        var exact: [String: TrainLookupMatch] = [:]
        var aliases: [String: TrainLookupMatch] = [:]

        for series in built {
            if grouped[series.lineName] == nil {
                orderedLines.append(series.lineName)
            }
            grouped[series.lineName, default: []].append(series)

            for num in series.trainNumbers {
                let match = TrainLookupMatch(trainNumber: num, series: series)
                let upper = num.uppercased()
                exact[upper] = match

                // Shorthand & padded aliases:
                // "201" -> "0201", "02001" -> "0201", "11052" -> "1152", "0167" -> "01067", "1425" -> "14025"
                if upper.count == 4, upper.allSatisfy(\.isNumber) {
                    if upper.hasPrefix("0") {
                        aliases[String(upper.dropFirst())] = match
                    }
                    let linePart = String(upper.prefix(2))
                    let seqPart = String(upper.suffix(2))
                    let padded5 = linePart + "0" + seqPart
                    aliases[padded5] = match
                }
                if upper.count == 5, upper.allSatisfy(\.isNumber) {
                    let linePart = String(upper.prefix(2))
                    let seqPart = String(upper.suffix(3))
                    if seqPart.hasPrefix("0") {
                        let short4 = linePart + String(seqPart.dropFirst())
                        aliases[short4] = match
                        if short4.hasPrefix("0") {
                            aliases[String(short4.dropFirst())] = match
                        }
                    }
                }
                if upper.hasPrefix("CRH6A-") {
                    let suffix = String(upper.dropFirst(6))
                    aliases[suffix] = match
                    aliases["CRH6A" + suffix] = match
                }
                if upper.hasPrefix("SMT-") {
                    aliases["SMT" + String(upper.dropFirst(4))] = match
                }
            }
        }

        self.lineNamesOrdered = orderedLines
        self.seriesByLine = grouped
        self.exactLookup = exact
        self.aliasLookup = aliases
    }

    func lookup(trainNumber rawInput: String) -> TrainLookupMatch? {
        let cleaned = rawInput
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
            .replacingOccurrences(of: " ", with: "")
        guard !cleaned.isEmpty else { return nil }

        if let direct = exactLookup[cleaned] ?? aliasLookup[cleaned] {
            return direct
        }

        // Smart 5/6-digit carriage number recognition (e.g. 11521 / 110521 -> 1152, 140251 -> 14025, JC40011 -> JC4001)
        if cleaned.allSatisfy(\.isNumber), cleaned.count == 5 || cleaned.count == 6,
           let lastChar = cleaned.last, ("1"..."8").contains(lastChar) {
            let base = String(cleaned.dropLast(1))
            if let hit = exactLookup[base] ?? aliasLookup[base] {
                return TrainLookupMatch(
                    trainNumber: hit.trainNumber,
                    series: hit.series,
                    matchedCarriageNumber: cleaned
                )
            }
            if cleaned.count == 5 {
                let zeroPrefixed = "0" + base
                if let hit = exactLookup[zeroPrefixed] ?? aliasLookup[zeroPrefixed] {
                    return TrainLookupMatch(
                        trainNumber: hit.trainNumber,
                        series: hit.series,
                        matchedCarriageNumber: cleaned
                    )
                }
            }
        }

        // Prefix-coded lines carriage number recognition (e.g. JC40011, JC400101, NH40012, T01051, CRH6A-042001)
        if cleaned.count >= 6 {
            if let lastChar = cleaned.last, ("1"..."8").contains(lastChar) {
                let drop1 = String(cleaned.dropLast(1))
                if let hit = exactLookup[drop1] ?? aliasLookup[drop1] {
                    return TrainLookupMatch(
                        trainNumber: hit.trainNumber,
                        series: hit.series,
                        matchedCarriageNumber: cleaned
                    )
                }
            }
            let tail2 = String(cleaned.suffix(2))
            if let carIdx = Int(tail2), (1...8).contains(carIdx), tail2.hasPrefix("0") {
                let drop2 = String(cleaned.dropLast(2))
                if let hit = exactLookup[drop2] ?? aliasLookup[drop2] {
                    return TrainLookupMatch(
                        trainNumber: hit.trainNumber,
                        series: hit.series,
                        matchedCarriageNumber: cleaned
                    )
                }
            }
        }

        return nil
    }

    func search(query rawQuery: String) -> (exactMatch: TrainLookupMatch?, matchingSeries: [MetroTrainSeries]) {
        let q = rawQuery
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
            .replacingOccurrences(of: " ", with: "")
        guard !q.isEmpty else { return (nil, []) }

        let exact = lookup(trainNumber: q)
        let matchedSeries = allSeries.filter { s in
            s.modelCode.uppercased().contains(q)
                || s.lineName.uppercased().contains(q)
                || (s.legacyCode?.uppercased().contains(q) == true)
                || s.manufacturer.uppercased().contains(q)
                || s.rangeLabel.uppercased().contains(q)
                || (exact?.series.id == s.id)
        }
        return (exact, matchedSeries)
    }

    func series(for modelCode: String) -> MetroTrainSeries? {
        allSeries.first { $0.modelCode == modelCode || $0.id == modelCode }
    }

    func lineVisual(for lineName: String) -> (color: Color, darkText: Bool)? {
        guard let first = seriesByLine[lineName]?.first else { return nil }
        return (first.lineColor, first.usesDarkForeground)
    }

    /// Resolves the bundled PNG base filename (without `.png`) in `TrainHeads/` for a model or train number.
    static func trainHeadAssetName(seriesID: String?, modelCode: String?, trainNumber: String?) -> String? {
        let cleanNum = trainNumber?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() ?? ""
        if cleanNum == "0952" {
            return "0952"
        }
        if cleanNum == "SMTC" {
            return "SMTC"
        }

        let candidates = [seriesID, modelCode]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() }
            .filter { !$0.isEmpty }

        for key in candidates {
            switch key {
            case "03A02", "04A02":
                return "03A02_04A02"
            case "APM300":
                return "T01"
            case "TR-08":
                return "SMT"
            case "CCD2031-4", "CCD2031-8", "CCD2031 (4编)", "CCD2031 (8编)", "NH-C", "市域C型 (南汇)":
                return "JC4001"
            case "CRH6A":
                return "CRH6A"
            default:
                if bundledHeadAssetNames.contains(key) {
                    return key
                }
            }
        }
        return nil
    }

    private static let bundledHeadAssetNames: Set<String> = [
        "01A02", "01A03", "01A04", "01A05", "01A06", "01A07",
        "02A01", "02A02", "02A03", "02A04", "02A05",
        "03A01", "03A02_04A02", "04A01",
        "05C01", "05C02",
        "06C01", "06C02", "06C03", "06C04",
        "07A01", "07A02", "07A03",
        "08C01", "08C02", "08C03", "08C04",
        "0952", "09A01", "09A02", "09A03", "09A04",
        "10A01", "10A02",
        "11A01", "11A02", "11A03",
        "12A01", "12A02", "12A03",
        "13A01", "13A02", "13A03",
        "14A01", "15A01",
        "16A01", "16A02",
        "17A01", "17A02",
        "18A01", "18A02",
        "21A01", "22A01",
        "CRH6A", "JC4001", "SMT", "SMTC", "T01"
    ]
}
