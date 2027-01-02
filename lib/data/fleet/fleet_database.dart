// 在役车型与车号库：57 种在役车型、1,315 列列车（不含已退役车型与非官方别称）。
// 数据表由旧版 Kotlin MetroFleetDatabase.kt 机械转换，保证逐条一致。

import '../network/metro_network.dart' show parseMetroHexColor;
import 'fleet_encyclopedia.dart';

class MetroTrainSeries {
  const MetroTrainSeries(this.id, this.modelCode, this.legacyCode, this.lineName, this.lineHexColor, this.formation,
      this.manufacturer, this.introYear, this.maxSpeedKmh, this.features, this.trainNumbers, this.rangeLabel);
  final String id;
  final String modelCode;
  final String? legacyCode;
  final String lineName;
  final String lineHexColor;
  final String formation;
  final String manufacturer;
  final String introYear;
  final int maxSpeedKmh;
  final String features;
  final List<String> trainNumbers;
  final String rangeLabel;

  int get lineColorArgb => parseMetroHexColor(lineHexColor);
  String? get headAssetName => MetroFleetDatabase.trainHeadAssetName(id, modelCode, null);
}

class TrainLookupMatch {
  const TrainLookupMatch(this.trainNumber, this.series, {this.matchedCarriageNumber});
  final String trainNumber;
  final MetroTrainSeries series;
  final String? matchedCarriageNumber;
  String get id => '${series.id}-$trainNumber';
  String? get headAssetName => MetroFleetDatabase.trainHeadAssetName(series.id, series.modelCode, trainNumber);
}

List<String> _rangeNums(String prefix, int from, int to, int digits, [Set<int> skipping = const {}]) {
  if (from > to) return const [];
  return [
    for (var n = from; n <= to; n++)
      if (!skipping.contains(n)) prefix + n.toString().padLeft(digits, '0'),
  ];
}

bool _allDigits(String s) => s.isNotEmpty && s.codeUnits.every((c) => c >= 48 && c <= 57);

final List<MetroTrainSeries> _allSeries = [
        // 1号线 (01A01 已退役，不收录)
        MetroTrainSeries(
            "01A02", "01A02", "DC01C", "1号线", "#E3002A", "8节A型 (6M2T)",
            "南车株洲电力机车（重组改造）", "2008", 80,
            "8节编组交流传动A型列车，经翻新改造持续在役",
            ["0111", "0112", "0113", "0115", "0116"], "0111–0113, 0115–0116"
        ),
        MetroTrainSeries(
            "01A03", "01A03", "AC01A/C", "1号线", "#E3002A", "8节A型 (6M2T)",
            "Adtranz / 西门子（株机扩编）", "1998", 80,
            "1号线首批交流传动列车扩编改造，已陆续升级电动门",
            _rangeNums("01", 17, 25, 2), "0117–0125"
        ),
        MetroTrainSeries(
            "01A04", "01A04", "AC01B", "1号线", "#E3002A", "8节A型 (6M2T)",
            "南车株洲电力机车", "2008", 80,
            "国产化制动与牵引系统，8节A型大运量编组",
            _rangeNums("01", 26, 37, 2), "0126–0137"
        ),
        MetroTrainSeries(
            "01A05", "01A05", "AC06", "1号线", "#E3002A", "8节A型 (6M2T)",
            "南车浦镇 / 上海阿尔斯通", "2006", 80,
            "1号线主力8节A型编组列车",
            _rangeNums("01", 40, 55, 2), "0140–0155"
        ),
        MetroTrainSeries(
            "01A06", "01A06", null, "1号线", "#E3002A", "8节A型 (6M2T)",
            "中车株洲电力机车", "2016", 80,
            "搭载LCU无触点逻辑控制单元的增购列车",
            _rangeNums("01", 56, 66, 2), "0156–0166"
        ),
        MetroTrainSeries(
            "01A07", "01A07", null, "1号线", "#E3002A", "8节A型 (6M2T)",
            "中车株洲电力机车", "2018", 80,
            "配备LCD动态线路图与部分车厢USB充电接口",
            _rangeNums("01", 67, 86, 3), "01067–01086"
        ),

        // 2号线
        MetroTrainSeries(
            "02A01", "02A01", "AC02", "2号线", "#86B81C", "8节A型 (6M2T)",
            "Adtranz / 西门子（株机扩编）", "1999", 80,
            "白底浅绿腰带涂装，已完成电动内藏门与CBTC信号改造",
            _rangeNums("02", 1, 16, 2), "0201–0216"
        ),
        MetroTrainSeries(
            "02A02", "02A02", "AC08", "2号线", "#86B81C", "8节A型 (6M2T)",
            "上海阿尔斯通 / 南车浦镇", "2007", 80,
            "Alstom Metropolis平台，采用外置滑轨门设计",
            _rangeNums("02", 33, 53, 2), "0233–0253"
        ),
        MetroTrainSeries(
            "02A03", "02A03", "AC17a", "2号线", "#86B81C", "8节A型 (6M2T)",
            "南京浦镇 / 上海阿尔斯通", "2009", 80,
            "2号线东西延伸主力8节A型编组列车",
            _rangeNums("02", 54, 69, 2), "0254–0269"
        ),
        MetroTrainSeries(
            "02A04", "02A04", "AC17b", "2号线", "#86B81C", "8节A型 (6M2T)",
            "南京浦镇 / 上海阿尔斯通", "2010", 80,
            "原东延伸4编组列车，现已全部扩编为8A贯通运行",
            _rangeNums("02", 70, 85, 2), "0270–0285"
        ),
        MetroTrainSeries(
            "02A05", "02A05", null, "2号线", "#86B81C", "8节A型 (6M2T)",
            "中车株洲电力机车", "2019", 80,
            "金属灰涂装配绿色腰带，2号线主力增购8A列车",
            _rangeNums("02", 86, 116, 3), "02086–02116"
        ),

        // 3号线
        MetroTrainSeries(
            "03A01", "03A01", "AC03", "3号线", "#FCD600", "6节A型 (4M2T)",
            "法国阿尔斯通 / 南车浦镇", "2000", 80,
            "3号线开通首批6节A型列车，车身带黄色线路标识",
            _rangeNums("03", 1, 28, 2), "0301–0328"
        ),
        MetroTrainSeries(
            "03A02", "03A02", "DKZ58", "3号线", "#FCD600", "6节A型 (4M2T)",
            "中车长春轨道客车", "2015", 80,
            "黄紫双色腰带涂装，支持与4号线跨线共用调配",
            _rangeNums("03", 29, 49, 2), "0329–0349"
        ),

        // 4号线
        MetroTrainSeries(
            "04A01", "04A01", "AC05", "4号线", "#5A2B8D", "6节A型 (4M2T)",
            "西门子 / 南车株洲电力机车", "2005", 80,
            "4号线环线主力6节A型列车，白底深紫腰带",
            _rangeNums("04", 1, 28, 2), "0401–0428"
        ),
        MetroTrainSeries(
            "04A02", "04A02", "DKZ58", "4号线", "#5A2B8D", "6节A型 (4M2T)",
            "中车长春轨道客车", "2015", 80,
            "3/4号线共用增能车型，黄紫双色腰带",
            _rangeNums("04", 29, 55, 2), "0429–0455"
        ),

        // 5号线
        MetroTrainSeries(
            "05C01", "05C01", "AC11", "5号线", "#96499A", "4节C型 (2M2T)",
            "上海阿尔斯通", "2003", 80,
            "4节编组C型车（车厢独立），主要担当东川路–闵行开发区支线",
            _rangeNums("05", 1, 18, 2, {14}), "0501–0513, 0515–0518"
        ),
        MetroTrainSeries(
            "05C02", "05C02", "CCD5001", "5号线", "#96499A", "6节C型 (4M2T)",
            "中车长春轨道客车", "2018", 80,
            "5号线南延伸6节全贯通C型主力列车",
            _rangeNums("05", 19, 51, 2), "0519–0551"
        ),

        // 6号线
        MetroTrainSeries(
            "06C01", "06C01", "AC12", "6号线", "#F0087D", "4节C型 (2M2T)",
            "上海阿尔斯通", "2007", 80,
            "6号线首批4节贯通C型车（无0604/0614编号）",
            _rangeNums("06", 1, 23, 2, {4, 14}), "0601–0623 (跳04/14)"
        ),
        MetroTrainSeries(
            "06C02", "06C02", "AC14A / DKZ20", "6号线", "#F0087D", "4节C型 (2M2T)",
            "长春轨道客车", "2009", 80,
            "采用日立牵引系统的第一批增购4节C型列车",
            _rangeNums("06", 25, 36, 2, {34}), "0625–0636 (跳34)"
        ),
        MetroTrainSeries(
            "06C03", "06C03", "AC14B / DKZ44", "6号线", "#F0087D", "4节C型 (2M2T)",
            "长春轨道客车", "2012", 80,
            "车头配备LED电子目的地显示屏的4C增购列车",
            _rangeNums("06", 37, 56, 2, {44, 54}), "0637–0656 (跳44/54)"
        ),
        MetroTrainSeries(
            "06C04", "06C04", "CCD5010", "6号线", "#F0087D", "4节C型 (2M2T)",
            "中车长春轨道客车", "2019", 80,
            "6号线最新批次增能4C列车，车内配备LCD动态线路图",
            _rangeNums("06", 57, 82, 3), "06057–06082"
        ),

        // 7号线
        MetroTrainSeries(
            "07A01", "07A01", "AC10", "7号线", "#EE782E", "6节A型 (4M2T)",
            "长客庞巴迪", "2009", 80,
            "7号线一期主力车型，Movia平台电动内藏门",
            _rangeNums("07", 1, 42, 2), "0701–0742"
        ),
        MetroTrainSeries(
            "07A02", "07A02", "DKZ100", "7号线", "#EE782E", "6节A型 (4M2T)",
            "中车长春轨道客车", "2016", 80,
            "7号线增能批次6节A型列车（0743搭载弓网检测设备）",
            _rangeNums("07", 43, 72, 2), "0743–0772"
        ),
        MetroTrainSeries(
            "07A03", "07A03", "CCD5030", "7号线", "#EE782E", "6节A型 (4M2T)",
            "中车长春轨道客车", "2019", 80,
            "7号线最新批次增购6A列车",
            _rangeNums("07", 73, 79, 3), "07073–07079"
        ),

        // 8号线
        MetroTrainSeries(
            "08C01", "08C01", "AC07", "8号线", "#01A2E2", "6节C型 (4M2T)",
            "阿尔斯通 / 南京浦镇", "2007", 80,
            "8号线一期开通首批6节C型列车",
            _rangeNums("08", 1, 28, 2), "0801–0828"
        ),
        MetroTrainSeries(
            "08C02", "08C02", "AC15A / DKZ21", "8号线", "#01A2E2", "7节C型 (5M2T)",
            "长春轨道客车", "2009", 80,
            "7节编组C型大运量增购列车",
            _rangeNums("08", 29, 46, 2), "0829–0846"
        ),
        MetroTrainSeries(
            "08C03", "08C03", "AC15B / DKZ39", "8号线", "#01A2E2", "7节C型 (5M2T)",
            "长春轨道客车", "2011", 80,
            "7节C型编组，配备LED动态线路显示",
            _rangeNums("08", 47, 66, 2), "0847–0866"
        ),
        MetroTrainSeries(
            "08C04", "08C04", "CCD5010", "8号线", "#01A2E2", "7节C型 (5M2T)",
            "中车长春轨道客车", "2019", 80,
            "8号线最新批次7节C型增购列车",
            _rangeNums("08", 67, 90, 3), "08067–08090"
        ),

        // 9号线
        MetroTrainSeries(
            "09A01", "09A01", "AC04", "9号线", "#69C7F4", "6节A型 (4M2T)",
            "长客庞巴迪", "2004", 80,
            "原1号线调拨至9号线，上海地铁唯一的鼓型车体结构",
            _rangeNums("09", 1, 10, 2), "0901–0910"
        ),
        MetroTrainSeries(
            "09A02", "09A02", "AC09A", "9号线", "#69C7F4", "6节A型 (4M2T)",
            "长客庞巴迪", "2009", 80,
            "9号线大批量主力6节A型编组列车",
            _rangeNums("09", 11, 51, 2), "0911–0951"
        ),
        MetroTrainSeries(
            "09A03", "09A03", "DKZ87", "9号线", "#69C7F4", "6节A型 (4M2T)",
            "中车长春轨道客车", "2015", 80,
            "9号线三期东延伸配套增购6A列车",
            _rangeNums("09", 52, 88, 2), "0952–0988"
        ),
        MetroTrainSeries(
            "09A04", "09A04", "CCD5018", "9号线", "#69C7F4", "6节A型 (4M2T)",
            "中车长春轨道客车", "2018", 80,
            "9号线最新批次增能6A列车",
            _rangeNums("09", 89, 105, 3), "09089–09105"
        ),

        // 10号线
        MetroTrainSeries(
            "10A01", "10A01", "AC13", "10号线", "#C6AFD4", "6节A型 (4M2T)",
            "南车浦镇 / 上海阿尔斯通", "2010", 80,
            "上海首条GoA4全自动无人驾驶线路初代主力列车",
            _rangeNums("10", 1, 41, 2), "1001–1041"
        ),
        MetroTrainSeries(
            "10A02", "10A02", null, "10号线", "#C6AFD4", "6节A型 (4M2T)",
            "中车浦镇 / 上海阿尔斯通", "2019", 80,
            "10号线二期增购GoA4全自动无人驾驶列车",
            _rangeNums("10", 42, 67, 3), "10042–10067"
        ),

        // 11号线
        MetroTrainSeries(
            "11A01", "11A01", "AC16", "11号线", "#871C2A", "6节A型 (4M2T)",
            "南车株洲电力机车", "2009", 100,
            "11号线一期主力6A列车，最高运行速度100km/h",
            _rangeNums("11", 1, 66, 2), "1101–1166"
        ),
        MetroTrainSeries(
            "11A02", "11A02", null, "11号线", "#871C2A", "6节A型 (4M2T)",
            "北车长春轨道客车", "2016", 100,
            "11号线昆山花桥段配套增购6A列车",
            _rangeNums("11", 67, 72, 2), "1167–1172"
        ),
        MetroTrainSeries(
            "11A03", "11A03", null, "11号线", "#871C2A", "6节A型 (4M2T)",
            "中车株洲电力机车", "2016", 100,
            "迪士尼段配套增购，升级LED照明与时代电气牵引系统",
            _rangeNums("11", 73, 82, 2), "1173–1182"
        ),

        // 12号线
        MetroTrainSeries(
            "12A01", "12A01", "AC09B", "12号线", "#007A61", "6节A型 (4M2T)",
            "长客庞巴迪", "2013", 80,
            "12号线一期开通主力6节A型列车",
            _rangeNums("12", 1, 41, 2), "1201–1241"
        ),
        MetroTrainSeries(
            "12A02", "12A02", null, "12号线", "#007A61", "6节A型 (4M2T)",
            "中车长春轨道客车", "2018", 80,
            "12号线第一批增能列车，配备LCD动态显示屏",
            _rangeNums("12", 42, 56, 2), "1242–1256"
        ),
        MetroTrainSeries(
            "12A03", "12A03", null, "12号线", "#007A61", "6节A型 (4M2T)",
            "中车长春轨道客车", "2020", 80,
            "车厢配备隐蔽式USB充电接口",
            _rangeNums("12", 57, 75, 3), "12057–12075"
        ),

        // 13号线
        MetroTrainSeries(
            "13A01", "13A01", "AC18", "13号线", "#EB81B9", "6节A型 (4M2T)",
            "南车南京浦镇车辆", "2012", 80,
            "13号线一期开通主力6节A型列车",
            _rangeNums("13", 1, 24, 2), "1301–1324"
        ),
        MetroTrainSeries(
            "13A02", "13A02", null, "13号线", "#EB81B9", "6节A型 (4M2T)",
            "中车南京浦镇车辆", "2017", 80,
            "13号线二/三期大批量增购6A列车",
            _rangeNums("13", 25, 62, 2), "1325–1362"
        ),

        // 14号线
        MetroTrainSeries(
            "14A01", "14A01", null, "14号线", "#818530", "8节A型 (6M2T)",
            "中车南京浦镇车辆", "2021", 80,
            "上海首条全线8节A型编组GoA4全自动无人驾驶列车",
            _rangeNums("14", 1, 49, 3), "14001–14049"
        ),

        // 15号线
        MetroTrainSeries(
            "15A01", "15A01", "CCD5026", "15号线", "#DAC17D", "6节A型 (4M2T)",
            "中车长春轨道客车 / 阿尔斯通", "2021", 80,
            "GoA4全自动无人驾驶6节A型列车",
            _rangeNums("15", 1, 54, 3), "15001–15054"
        ),

        // 16号线
        MetroTrainSeries(
            "16A01", "16A01", "AC19", "16号线", "#98D1C0", "3节/6节重联A型",
            "南车株洲电力机车", "2013", 120,
            "第三轨供电120km/h快线，支持大站车与直达车交路",
            _rangeNums("16", 1, 46, 2), "1601–1646"
        ),
        MetroTrainSeries(
            "16A02", "16A02", null, "16号线", "#98D1C0", "6节A型全贯通",
            "中车株洲电力机车", "2020", 120,
            "6节全贯通纵排大载客布局，适配临港高峰大客流",
            _rangeNums("16", 47, 61, 3), "16047–16061"
        ),

        // 17号线
        MetroTrainSeries(
            "17A01", "17A01", null, "17号线", "#B85A4E", "6节A型 (4M2T)",
            "中车长春轨道客车", "2017", 100,
            "青浦快线第三轨供电，最高设计时速100km/h",
            _rangeNums("17", 1, 28, 2), "1701–1728"
        ),
        MetroTrainSeries(
            "17A02", "17A02", null, "17号线", "#B85A4E", "6节A型 (4M2T)",
            "中车长春轨道客车", "2024", 100,
            "西岑延伸段配套增购智能列车",
            _rangeNums("17", 29, 38, 3), "17029–17038"
        ),

        // 18号线
        MetroTrainSeries(
            "18A01", "18A01", null, "18号线", "#D0970A", "6节A型 (4M2T)",
            "中车株洲电力机车", "2020", 90,
            "GoA4全自动无人驾驶，配备木纹内饰及无线/USB充电",
            _rangeNums("18", 1, 50, 3), "18001–18050"
        ),
        MetroTrainSeries(
            "18A02", "18A02", null, "18号线", "#D0970A", "6节A型 (4M2T)",
            "中车株洲电力机车", "2025", 90,
            "18号线二期增购GoA4无人驾驶列车",
            _rangeNums("18", 51, 62, 3), "18051–18062"
        ),

        // 22号线（崇明线）
        MetroTrainSeries(
            "22A01", "22A01", "市域A型", "22号线", "#5B2E7A", "3节/6节灵活编组",
            "中车南京浦镇车辆", "2026", 120,
            "崇明线GoA4全自动快线，支持正线灵活重联",
            _rangeNums("22", 1, 24, 3), "22001–22024"
        ),

        // 浦江线
        MetroTrainSeries(
            "APM300", "APM300", "Innovia APM", "浦江线", "#B5B5B6", "4节全动车无司机室",
            "中车浦镇庞巴迪", "2018", 80,
            "全自动无人驾驶胶轮捷运系统",
            _rangeNums("T01", 1, 11, 2), "T0101–T0111"
        ),

        // 磁浮线
        MetroTrainSeries(
            "TR-08", "TR-08", "Transrapid SMT", "磁浮线", "#008B9A", "4/5节常导磁浮编组",
            "西门子 / 蒂森克虏伯 / 中车四方", "2002", 431,
            "商业运营常导高速磁浮列车，运营最高时速300–431km/h",
            ["SMT-01", "SMT-02", "SMT-03", "SMT-04"], "SMT-01–SMT-04"
        ),

        // 机场联络线
        MetroTrainSeries(
            "CCD2031-4", "CCD2031 (4编)", "市域C型", "机场联络线", "#6D7682", "4节市域C型 (可重联)",
            "中车长春轨道客车", "2024", 160,
            "虹桥–浦东双机场市域快线，支持4+4重联运行",
            _rangeNums("JC4", 1, 14, 3), "JC4001–JC4014"
        ),
        MetroTrainSeries(
            "CCD2031-8", "CCD2031 (8编)", "市域C型", "机场联络线", "#6D7682", "8节市域C型 (4M4T)",
            "中车长春轨道客车", "2024", 160,
            "8节大编组市域动车组，最高运行时速160km/h",
            _rangeNums("JC8", 1, 7, 3), "JC8001–JC8007"
        ),

        // 南汇线
        MetroTrainSeries(
            "NH-C", "市域C型 (南汇)", null, "南汇线", "#6D7682", "4节市域C型",
            "中车长春轨道客车", "2026", 160,
            "浦东机场直连临港滴水湖，160km/h市域快线",
            _rangeNums("NH4", 1, 12, 3), "NH4001–NH4012"
        ),

        // 金山铁路 (在役主力 CRH6A)
        MetroTrainSeries(
            "CRH6A", "CRH6A", null, "金山铁路", "#5A6068", "8节市域动车组",
            "中车青岛四方", "2017", 160,
            "单侧三开门快起快停，上海南站–金山卫主力在役车型",
            _rangeNums("CRH6A-", 420, 435, 4), "CRH6A-0420–0435"
        ),
];

class MetroFleetDatabase {
  MetroFleetDatabase._();

  static List<MetroTrainSeries> get allSeries => _allSeries;
  static late final List<String> lineNamesOrdered;
  static late final Map<String, List<MetroTrainSeries>> seriesByLine;
  static late final Map<String, TrainLookupMatch> _exact;
  static late final Map<String, TrainLookupMatch> _alias;
  static bool _ready = false;

  static int get totalTrainCount => _allSeries.fold(0, (a, s) => a + s.trainNumbers.length);

  static void ensureIndexed() {
    if (_ready) return;
    _ready = true;
    final ordered = <String>[];
    final grouped = <String, List<MetroTrainSeries>>{};
    final exact = <String, TrainLookupMatch>{};
    final aliases = <String, TrainLookupMatch>{};
    for (final s in _allSeries) {
      if (!grouped.containsKey(s.lineName)) ordered.add(s.lineName);
      grouped.putIfAbsent(s.lineName, () => []).add(s);
      for (final num in s.trainNumbers) {
        final match = TrainLookupMatch(num, s);
        final upper = num.toUpperCase();
        exact[upper] = match;
        if (upper.length == 4 && _allDigits(upper)) {
          if (upper.startsWith('0')) aliases[upper.substring(1)] = match;
          aliases['${upper.substring(0, 2)}0${upper.substring(2)}'] = match;
        }
        if (upper.length == 5 && _allDigits(upper)) {
          final seq = upper.substring(2);
          if (seq.startsWith('0')) {
            final short4 = upper.substring(0, 2) + seq.substring(1);
            aliases[short4] = match;
            if (short4.startsWith('0')) aliases[short4.substring(1)] = match;
          }
        }
        if (upper.startsWith('CRH6A-')) {
          final suffix = upper.substring(6);
          aliases[suffix] = match;
          aliases['CRH6A$suffix'] = match;
        }
        if (upper.startsWith('SMT-')) aliases['SMT${upper.substring(4)}'] = match;
      }
    }
    lineNamesOrdered = ordered;
    seriesByLine = grouped;
    _exact = exact;
    _alias = aliases;
  }

  static TrainLookupMatch? _find(String k) => _exact[k] ?? _alias[k];

  /// 车号始终保留前导零。兼容中文输入法、粘贴的空格和不同横线。
  static String normalize(String raw) => String.fromCharCodes(
    raw.codeUnits.map((u) => u >= 0xff01 && u <= 0xff5e ? u - 0xfee0 : u),
  ).toUpperCase().replaceAll(RegExp(r'\s+'), '').replaceAll(RegExp('[‐‑‒–—−]'), '-');

  static TrainLookupMatch? lookup(String rawInput) {
    ensureIndexed();
    final cleaned = normalize(rawInput);
    if (cleaned.isEmpty) return null;
    final direct = _find(cleaned);
    if (direct != null) return direct;

    TrainLookupMatch withCar(TrainLookupMatch m) => TrainLookupMatch(m.trainNumber, m.series, matchedCarriageNumber: cleaned);
    final last = cleaned[cleaned.length - 1];
    final lastIsCar = last.compareTo('1') >= 0 && last.compareTo('8') <= 0 && last.length == 1;

    // 5/6 位车厢号识别（11521 / 110521 → 1152，140251 → 14025）
    if (_allDigits(cleaned) && (cleaned.length == 5 || cleaned.length == 6) && lastIsCar) {
      final base = cleaned.substring(0, cleaned.length - 1);
      final m = _find(base);
      if (m != null) return withCar(m);
      if (cleaned.length == 5) {
        final m0 = _find('0$base');
        if (m0 != null) return withCar(m0);
      }
    }
    // 带前缀线路的车厢号（JC40011、JC400101、NH40012、T01051、CRH6A-042001）
    if (cleaned.length >= 6) {
      if (lastIsCar) {
        final m = _find(cleaned.substring(0, cleaned.length - 1));
        if (m != null) return withCar(m);
      }
      final tail2 = cleaned.substring(cleaned.length - 2);
      final carIdx = int.tryParse(tail2);
      if (carIdx != null && carIdx >= 1 && carIdx <= 8 && tail2.startsWith('0')) {
        final m = _find(cleaned.substring(0, cleaned.length - 2));
        if (m != null) return withCar(m);
      }
    }
    return null;
  }

  static (TrainLookupMatch?, List<MetroTrainSeries>) search(String rawQuery) => searchCatalog(_allSeries, rawQuery, lookup(rawQuery));

  static (TrainLookupMatch?, List<MetroTrainSeries>) searchCatalog(
    List<MetroTrainSeries> catalog,
    String rawQuery,
    TrainLookupMatch? exact,
  ) {
    final q = normalize(rawQuery).replaceAll('-', '');
    if (q.isEmpty) return (exact, const []);
    final matches = <MetroTrainSeries>[];
    for (final s in catalog) {
      final enc = FleetEncyclopedia.of(s.id);
      final fields = [
        s.id,
        s.modelCode,
        ?s.legacyCode,
        s.lineName,
        s.manufacturer,
        s.formation,
        s.features,
        s.rangeLabel,
        if (enc != null) enc.searchableText,
      ];
      if (exact?.series.id == s.id ||
          fields.any((field) => normalize(field).replaceAll('-', '').contains(q)) ||
          (q.length >= 3 && s.trainNumbers.any((n) => n.replaceAll('-', '').startsWith(q)))) {
        matches.add(s);
      }
    }
    return (exact, matches);
  }

  static MetroTrainSeries? series(String modelCode) {
    for (final s in _allSeries) {
      if (s.modelCode == modelCode || s.id == modelCode) return s;
    }
    return null;
  }

  static int? lineColor(String lineName) {
    ensureIndexed();
    final first = seriesByLine[lineName]?.firstOrNull;
    return first?.lineColorArgb;
  }

  static const _bundledHeads = {
    '01A02', '01A03', '01A04', '01A05', '01A06', '01A07', '02A01', '02A02', '02A03', '02A04', '02A05', //
    '03A01', '03A02_04A02', '04A01', '05C01', '05C02', '06C01', '06C02', '06C03', '06C04', //
    '07A01', '07A02', '07A03', '08C01', '08C02', '08C03', '08C04', '0952', '09A01', '09A02', '09A03', '09A04', //
    '10A01', '10A02', '11A01', '11A02', '11A03', '12A01', '12A02', '12A03', '13A01', '13A02', '13A03', //
    '14A01', '15A01', '16A01', '16A02', '17A01', '17A02', '18A01', '18A02', '21A01', '22A01', //
    'CRH6A', 'JC4001', 'SMT', 'SMTC', 'T01', //
    'GY01B', 'GY02B', 'GY03B', 'GYS1B', 'BJ01', 'GZ18', 'SZ14', 'HZ01',
  };

  static String? trainHeadAssetName(String? seriesId, String? modelCode, String? trainNumber) {
    final cleanNum = (trainNumber ?? '').trim().toUpperCase();
    if (cleanNum == '0952') return '0952';
    if (cleanNum == 'SMTC') return 'SMTC';
    for (final raw in [seriesId, modelCode]) {
      if (raw == null) continue;
      final key = raw.trim().toUpperCase();
      if (key.isEmpty) continue;
      switch (key) {
        case '03A02' || '04A02':
          return '03A02_04A02';
        case 'DKZ4':
          return 'BJ01';
        case 'GZ18D':
          return 'GZ18';
        case 'SZ14A':
          return 'SZ14';
        case 'PM0G':
          return 'HZ01';
        case 'APM300':
          return 'T01';
        case 'TR-08':
          return 'SMT';
        case 'CCD2031-4' || 'CCD2031-8' || 'CCD2031 (4编)' || 'CCD2031 (8编)' || 'NH-C' || '市域C型 (南汇)':
          return 'JC4001';
        case 'CRH6A':
          return 'CRH6A';
        default:
          if (_bundledHeads.contains(key)) return key;
      }
    }
    return null;
  }

  static String? headAssetPath(String? name) => name == null ? null : 'assets/train_heads/$name.png';

  static int naturalCompare(String a, String b) {
    bool isD(int c) => c >= 48 && c <= 57;
    var i = 0, j = 0;
    while (i < a.length && j < b.length) {
      final ca = a.codeUnitAt(i), cb = b.codeUnitAt(j);
      if (isD(ca) && isD(cb)) {
        var ie = i;
        while (ie < a.length && isD(a.codeUnitAt(ie))) {
          ie++;
        }
        var je = j;
        while (je < b.length && isD(b.codeUnitAt(je))) {
          je++;
        }
        final na = int.tryParse(a.substring(i, ie)) ?? 0;
        final nb = int.tryParse(b.substring(j, je)) ?? 0;
        if (na != nb) return na.compareTo(nb);
        if (ie - i != je - j) return (ie - i).compareTo(je - j);
        i = ie;
        j = je;
      } else {
        final cmp = a[i].toUpperCase().compareTo(b[j].toUpperCase());
        if (cmp != 0) return cmp;
        i++;
        j++;
      }
    }
    return a.length.compareTo(b.length);
  }
}
