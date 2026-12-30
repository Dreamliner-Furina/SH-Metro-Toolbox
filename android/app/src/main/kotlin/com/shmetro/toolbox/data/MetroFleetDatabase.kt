package com.shmetro.toolbox.data

import java.util.Locale

data class MetroTrainSeries(
    val id: String,
    val modelCode: String,
    val legacyCode: String?,
    val lineName: String,
    val lineHexColor: String,
    val formation: String,
    val manufacturer: String,
    val introYear: String,
    val maxSpeedKmh: Int,
    val features: String,
    val trainNumbers: List<String>,
    val rangeLabel: String
) {
    val lineColorArgb: Long get() = parseMetroHexColor(lineHexColor)
    val usesDarkForeground: Boolean
        get() = lineHexColor.uppercase() in setOf("#FCD600", "#DAC17D", "#98D1C0")
    val headAssetName: String?
        get() = MetroFleetDatabase.trainHeadAssetName(id, modelCode, null)
}

data class TrainLookupMatch(
    val trainNumber: String,
    val series: MetroTrainSeries,
    val matchedCarriageNumber: String? = null
) {
    val id: String get() = "${series.id}-$trainNumber"
    val headAssetName: String?
        get() = MetroFleetDatabase.trainHeadAssetName(series.id, series.modelCode, trainNumber)
}

/**
 * Active-only Shanghai Rail Transit rolling stock database (57 series, 1,315 trains).
 * Retired models (e.g. 01A01, CRH2A) and railfan nicknames are intentionally excluded.
 */
object MetroFleetDatabase {
    private fun rangeNums(
        prefix: String,
        from: Int,
        to: Int,
        digits: Int,
        skipping: Set<Int> = emptySet()
    ): List<String> {
        if (from > to) return emptyList()
        val fmt = "%0${digits}d"
        return (from..to).mapNotNull { n ->
            if (n in skipping) null else prefix + String.format(Locale.US, fmt, n)
        }
    }

    val allSeries: List<MetroTrainSeries> = listOf(
        // 1号线 (01A01 已退役，不收录)
        MetroTrainSeries(
            "01A02", "01A02", "DC01C", "1号线", "#E3002A", "8节A型 (6M2T)",
            "南车株洲电力机车（重组改造）", "2008", 80,
            "8节编组交流传动A型列车，经翻新改造持续在役",
            listOf("0111", "0112", "0113", "0115", "0116"), "0111–0113, 0115–0116"
        ),
        MetroTrainSeries(
            "01A03", "01A03", "AC01A/C", "1号线", "#E3002A", "8节A型 (6M2T)",
            "Adtranz / 西门子（株机扩编）", "1998", 80,
            "1号线首批交流传动列车扩编改造，已陆续升级电动门",
            rangeNums("01", 17, 25, 2), "0117–0125"
        ),
        MetroTrainSeries(
            "01A04", "01A04", "AC01B", "1号线", "#E3002A", "8节A型 (6M2T)",
            "南车株洲电力机车", "2008", 80,
            "国产化制动与牵引系统，8节A型大运量编组",
            rangeNums("01", 26, 37, 2), "0126–0137"
        ),
        MetroTrainSeries(
            "01A05", "01A05", "AC06", "1号线", "#E3002A", "8节A型 (6M2T)",
            "南车浦镇 / 上海阿尔斯通", "2006", 80,
            "1号线主力8节A型编组列车",
            rangeNums("01", 40, 55, 2), "0140–0155"
        ),
        MetroTrainSeries(
            "01A06", "01A06", null, "1号线", "#E3002A", "8节A型 (6M2T)",
            "中车株洲电力机车", "2016", 80,
            "搭载LCU无触点逻辑控制单元的增购列车",
            rangeNums("01", 56, 66, 2), "0156–0166"
        ),
        MetroTrainSeries(
            "01A07", "01A07", null, "1号线", "#E3002A", "8节A型 (6M2T)",
            "中车株洲电力机车", "2018", 80,
            "配备LCD动态线路图与部分车厢USB充电接口",
            rangeNums("01", 67, 86, 3), "01067–01086"
        ),

        // 2号线
        MetroTrainSeries(
            "02A01", "02A01", "AC02", "2号线", "#86B81C", "8节A型 (6M2T)",
            "Adtranz / 西门子（株机扩编）", "1999", 80,
            "白底浅绿腰带涂装，已完成电动内藏门与CBTC信号改造",
            rangeNums("02", 1, 16, 2), "0201–0216"
        ),
        MetroTrainSeries(
            "02A02", "02A02", "AC08", "2号线", "#86B81C", "8节A型 (6M2T)",
            "上海阿尔斯通 / 南车浦镇", "2007", 80,
            "Alstom Metropolis平台，采用外置滑轨门设计",
            rangeNums("02", 33, 53, 2), "0233–0253"
        ),
        MetroTrainSeries(
            "02A03", "02A03", "AC17a", "2号线", "#86B81C", "8节A型 (6M2T)",
            "南京浦镇 / 上海阿尔斯通", "2009", 80,
            "2号线东西延伸主力8节A型编组列车",
            rangeNums("02", 54, 69, 2), "0254–0269"
        ),
        MetroTrainSeries(
            "02A04", "02A04", "AC17b", "2号线", "#86B81C", "8节A型 (6M2T)",
            "南京浦镇 / 上海阿尔斯通", "2010", 80,
            "原东延伸4编组列车，现已全部扩编为8A贯通运行",
            rangeNums("02", 70, 85, 2), "0270–0285"
        ),
        MetroTrainSeries(
            "02A05", "02A05", null, "2号线", "#86B81C", "8节A型 (6M2T)",
            "中车株洲电力机车", "2019", 80,
            "金属灰涂装配绿色腰带，2号线主力增购8A列车",
            rangeNums("02", 86, 116, 3), "02086–02116"
        ),

        // 3号线
        MetroTrainSeries(
            "03A01", "03A01", "AC03", "3号线", "#FCD600", "6节A型 (4M2T)",
            "法国阿尔斯通 / 南车浦镇", "2000", 80,
            "3号线开通首批6节A型列车，车身带黄色线路标识",
            rangeNums("03", 1, 28, 2), "0301–0328"
        ),
        MetroTrainSeries(
            "03A02", "03A02", "DKZ58", "3号线", "#FCD600", "6节A型 (4M2T)",
            "中车长春轨道客车", "2015", 80,
            "黄紫双色腰带涂装，支持与4号线跨线共用调配",
            rangeNums("03", 29, 49, 2), "0329–0349"
        ),

        // 4号线
        MetroTrainSeries(
            "04A01", "04A01", "AC05", "4号线", "#5A2B8D", "6节A型 (4M2T)",
            "西门子 / 南车株洲电力机车", "2005", 80,
            "4号线环线主力6节A型列车，白底深紫腰带",
            rangeNums("04", 1, 28, 2), "0401–0428"
        ),
        MetroTrainSeries(
            "04A02", "04A02", "DKZ58", "4号线", "#5A2B8D", "6节A型 (4M2T)",
            "中车长春轨道客车", "2015", 80,
            "3/4号线共用增能车型，黄紫双色腰带",
            rangeNums("04", 29, 55, 2), "0429–0455"
        ),

        // 5号线
        MetroTrainSeries(
            "05C01", "05C01", "AC11", "5号线", "#96499A", "4节C型 (2M2T)",
            "上海阿尔斯通", "2003", 80,
            "4节编组C型车（车厢独立），主要担当东川路–闵行开发区支线",
            rangeNums("05", 1, 18, 2, setOf(14)), "0501–0513, 0515–0518"
        ),
        MetroTrainSeries(
            "05C02", "05C02", "CCD5001", "5号线", "#96499A", "6节C型 (4M2T)",
            "中车长春轨道客车", "2018", 80,
            "5号线南延伸6节全贯通C型主力列车",
            rangeNums("05", 19, 51, 2), "0519–0551"
        ),

        // 6号线
        MetroTrainSeries(
            "06C01", "06C01", "AC12", "6号线", "#F0087D", "4节C型 (2M2T)",
            "上海阿尔斯通", "2007", 80,
            "6号线首批4节贯通C型车（无0604/0614编号）",
            rangeNums("06", 1, 23, 2, setOf(4, 14)), "0601–0623 (跳04/14)"
        ),
        MetroTrainSeries(
            "06C02", "06C02", "AC14A / DKZ20", "6号线", "#F0087D", "4节C型 (2M2T)",
            "长春轨道客车", "2009", 80,
            "采用日立牵引系统的第一批增购4节C型列车",
            rangeNums("06", 25, 36, 2, setOf(34)), "0625–0636 (跳34)"
        ),
        MetroTrainSeries(
            "06C03", "06C03", "AC14B / DKZ44", "6号线", "#F0087D", "4节C型 (2M2T)",
            "长春轨道客车", "2012", 80,
            "车头配备LED电子目的地显示屏的4C增购列车",
            rangeNums("06", 37, 56, 2, setOf(44, 54)), "0637–0656 (跳44/54)"
        ),
        MetroTrainSeries(
            "06C04", "06C04", "CCD5010", "6号线", "#F0087D", "4节C型 (2M2T)",
            "中车长春轨道客车", "2019", 80,
            "6号线最新批次增能4C列车，车内配备LCD动态线路图",
            rangeNums("06", 57, 82, 3), "06057–06082"
        ),

        // 7号线
        MetroTrainSeries(
            "07A01", "07A01", "AC10", "7号线", "#EE782E", "6节A型 (4M2T)",
            "长客庞巴迪", "2009", 80,
            "7号线一期主力车型，Movia平台电动内藏门",
            rangeNums("07", 1, 42, 2), "0701–0742"
        ),
        MetroTrainSeries(
            "07A02", "07A02", "DKZ100", "7号线", "#EE782E", "6节A型 (4M2T)",
            "中车长春轨道客车", "2016", 80,
            "7号线增能批次6节A型列车（0743搭载弓网检测设备）",
            rangeNums("07", 43, 72, 2), "0743–0772"
        ),
        MetroTrainSeries(
            "07A03", "07A03", "CCD5030", "7号线", "#EE782E", "6节A型 (4M2T)",
            "中车长春轨道客车", "2019", 80,
            "7号线最新批次增购6A列车",
            rangeNums("07", 73, 79, 3), "07073–07079"
        ),

        // 8号线
        MetroTrainSeries(
            "08C01", "08C01", "AC07", "8号线", "#01A2E2", "6节C型 (4M2T)",
            "阿尔斯通 / 南京浦镇", "2007", 80,
            "8号线一期开通首批6节C型列车",
            rangeNums("08", 1, 28, 2), "0801–0828"
        ),
        MetroTrainSeries(
            "08C02", "08C02", "AC15A / DKZ21", "8号线", "#01A2E2", "7节C型 (5M2T)",
            "长春轨道客车", "2009", 80,
            "7节编组C型大运量增购列车",
            rangeNums("08", 29, 46, 2), "0829–0846"
        ),
        MetroTrainSeries(
            "08C03", "08C03", "AC15B / DKZ39", "8号线", "#01A2E2", "7节C型 (5M2T)",
            "长春轨道客车", "2011", 80,
            "7节C型编组，配备LED动态线路显示",
            rangeNums("08", 47, 66, 2), "0847–0866"
        ),
        MetroTrainSeries(
            "08C04", "08C04", "CCD5010", "8号线", "#01A2E2", "7节C型 (5M2T)",
            "中车长春轨道客车", "2019", 80,
            "8号线最新批次7节C型增购列车",
            rangeNums("08", 67, 90, 3), "08067–08090"
        ),

        // 9号线
        MetroTrainSeries(
            "09A01", "09A01", "AC04", "9号线", "#69C7F4", "6节A型 (4M2T)",
            "长客庞巴迪", "2004", 80,
            "原1号线调拨至9号线，上海地铁唯一的鼓型车体结构",
            rangeNums("09", 1, 10, 2), "0901–0910"
        ),
        MetroTrainSeries(
            "09A02", "09A02", "AC09A", "9号线", "#69C7F4", "6节A型 (4M2T)",
            "长客庞巴迪", "2009", 80,
            "9号线大批量主力6节A型编组列车",
            rangeNums("09", 11, 51, 2), "0911–0951"
        ),
        MetroTrainSeries(
            "09A03", "09A03", "DKZ87", "9号线", "#69C7F4", "6节A型 (4M2T)",
            "中车长春轨道客车", "2015", 80,
            "9号线三期东延伸配套增购6A列车",
            rangeNums("09", 52, 88, 2), "0952–0988"
        ),
        MetroTrainSeries(
            "09A04", "09A04", "CCD5018", "9号线", "#69C7F4", "6节A型 (4M2T)",
            "中车长春轨道客车", "2018", 80,
            "9号线最新批次增能6A列车",
            rangeNums("09", 89, 105, 3), "09089–09105"
        ),

        // 10号线
        MetroTrainSeries(
            "10A01", "10A01", "AC13", "10号线", "#C6AFD4", "6节A型 (4M2T)",
            "南车浦镇 / 上海阿尔斯通", "2010", 80,
            "上海首条GoA4全自动无人驾驶线路初代主力列车",
            rangeNums("10", 1, 41, 2), "1001–1041"
        ),
        MetroTrainSeries(
            "10A02", "10A02", null, "10号线", "#C6AFD4", "6节A型 (4M2T)",
            "中车浦镇 / 上海阿尔斯通", "2019", 80,
            "10号线二期增购GoA4全自动无人驾驶列车",
            rangeNums("10", 42, 67, 3), "10042–10067"
        ),

        // 11号线
        MetroTrainSeries(
            "11A01", "11A01", "AC16", "11号线", "#871C2A", "6节A型 (4M2T)",
            "南车株洲电力机车", "2009", 100,
            "11号线一期主力6A列车，最高运行速度100km/h",
            rangeNums("11", 1, 66, 2), "1101–1166"
        ),
        MetroTrainSeries(
            "11A02", "11A02", null, "11号线", "#871C2A", "6节A型 (4M2T)",
            "北车长春轨道客车", "2016", 100,
            "11号线昆山花桥段配套增购6A列车",
            rangeNums("11", 67, 72, 2), "1167–1172"
        ),
        MetroTrainSeries(
            "11A03", "11A03", null, "11号线", "#871C2A", "6节A型 (4M2T)",
            "中车株洲电力机车", "2016", 100,
            "迪士尼段配套增购，升级LED照明与时代电气牵引系统",
            rangeNums("11", 73, 82, 2), "1173–1182"
        ),

        // 12号线
        MetroTrainSeries(
            "12A01", "12A01", "AC09B", "12号线", "#007A61", "6节A型 (4M2T)",
            "长客庞巴迪", "2013", 80,
            "12号线一期开通主力6节A型列车",
            rangeNums("12", 1, 41, 2), "1201–1241"
        ),
        MetroTrainSeries(
            "12A02", "12A02", null, "12号线", "#007A61", "6节A型 (4M2T)",
            "中车长春轨道客车", "2018", 80,
            "12号线第一批增能列车，配备LCD动态显示屏",
            rangeNums("12", 42, 56, 2), "1242–1256"
        ),
        MetroTrainSeries(
            "12A03", "12A03", null, "12号线", "#007A61", "6节A型 (4M2T)",
            "中车长春轨道客车", "2020", 80,
            "车厢配备隐蔽式USB充电接口",
            rangeNums("12", 57, 75, 3), "12057–12075"
        ),

        // 13号线
        MetroTrainSeries(
            "13A01", "13A01", "AC18", "13号线", "#EB81B9", "6节A型 (4M2T)",
            "南车南京浦镇车辆", "2012", 80,
            "13号线一期开通主力6节A型列车",
            rangeNums("13", 1, 24, 2), "1301–1324"
        ),
        MetroTrainSeries(
            "13A02", "13A02", null, "13号线", "#EB81B9", "6节A型 (4M2T)",
            "中车南京浦镇车辆", "2017", 80,
            "13号线二/三期大批量增购6A列车",
            rangeNums("13", 25, 62, 2), "1325–1362"
        ),

        // 14号线
        MetroTrainSeries(
            "14A01", "14A01", null, "14号线", "#818530", "8节A型 (6M2T)",
            "中车南京浦镇车辆", "2021", 80,
            "上海首条全线8节A型编组GoA4全自动无人驾驶列车",
            rangeNums("14", 1, 49, 3), "14001–14049"
        ),

        // 15号线
        MetroTrainSeries(
            "15A01", "15A01", "CCD5026", "15号线", "#DAC17D", "6节A型 (4M2T)",
            "中车长春轨道客车 / 阿尔斯通", "2021", 80,
            "GoA4全自动无人驾驶6节A型列车",
            rangeNums("15", 1, 54, 3), "15001–15054"
        ),

        // 16号线
        MetroTrainSeries(
            "16A01", "16A01", "AC19", "16号线", "#98D1C0", "3节/6节重联A型",
            "南车株洲电力机车", "2013", 120,
            "第三轨供电120km/h快线，支持大站车与直达车交路",
            rangeNums("16", 1, 46, 2), "1601–1646"
        ),
        MetroTrainSeries(
            "16A02", "16A02", null, "16号线", "#98D1C0", "6节A型全贯通",
            "中车株洲电力机车", "2020", 120,
            "6节全贯通纵排大载客布局，适配临港高峰大客流",
            rangeNums("16", 47, 61, 3), "16047–16061"
        ),

        // 17号线
        MetroTrainSeries(
            "17A01", "17A01", null, "17号线", "#B85A4E", "6节A型 (4M2T)",
            "中车长春轨道客车", "2017", 100,
            "青浦快线第三轨供电，最高设计时速100km/h",
            rangeNums("17", 1, 28, 2), "1701–1728"
        ),
        MetroTrainSeries(
            "17A02", "17A02", null, "17号线", "#B85A4E", "6节A型 (4M2T)",
            "中车长春轨道客车", "2024", 100,
            "西岑延伸段配套增购智能列车",
            rangeNums("17", 29, 38, 3), "17029–17038"
        ),

        // 18号线
        MetroTrainSeries(
            "18A01", "18A01", null, "18号线", "#D0970A", "6节A型 (4M2T)",
            "中车株洲电力机车", "2020", 90,
            "GoA4全自动无人驾驶，配备木纹内饰及无线/USB充电",
            rangeNums("18", 1, 50, 3), "18001–18050"
        ),
        MetroTrainSeries(
            "18A02", "18A02", null, "18号线", "#D0970A", "6节A型 (4M2T)",
            "中车株洲电力机车", "2025", 90,
            "18号线二期增购GoA4无人驾驶列车",
            rangeNums("18", 51, 62, 3), "18051–18062"
        ),

        // 22号线（崇明线）
        MetroTrainSeries(
            "22A01", "22A01", "市域A型", "22号线", "#5B2E7A", "3节/6节灵活编组",
            "中车南京浦镇车辆", "2026", 120,
            "崇明线GoA4全自动快线，支持正线灵活重联",
            rangeNums("22", 1, 24, 3), "22001–22024"
        ),

        // 浦江线
        MetroTrainSeries(
            "APM300", "APM300", "Innovia APM", "浦江线", "#B5B5B6", "4节全动车无司机室",
            "中车浦镇庞巴迪", "2018", 80,
            "全自动无人驾驶胶轮捷运系统",
            rangeNums("T01", 1, 11, 2), "T0101–T0111"
        ),

        // 磁浮线
        MetroTrainSeries(
            "TR-08", "TR-08", "Transrapid SMT", "磁浮线", "#008B9A", "4/5节常导磁浮编组",
            "西门子 / 蒂森克虏伯 / 中车四方", "2002", 431,
            "商业运营常导高速磁浮列车，运营最高时速300–431km/h",
            listOf("SMT-01", "SMT-02", "SMT-03", "SMT-04"), "SMT-01–SMT-04"
        ),

        // 机场联络线
        MetroTrainSeries(
            "CCD2031-4", "CCD2031 (4编)", "市域C型", "机场联络线", "#6D7682", "4节市域C型 (可重联)",
            "中车长春轨道客车", "2024", 160,
            "虹桥–浦东双机场市域快线，支持4+4重联运行",
            rangeNums("JC4", 1, 14, 3), "JC4001–JC4014"
        ),
        MetroTrainSeries(
            "CCD2031-8", "CCD2031 (8编)", "市域C型", "机场联络线", "#6D7682", "8节市域C型 (4M4T)",
            "中车长春轨道客车", "2024", 160,
            "8节大编组市域动车组，最高运行时速160km/h",
            rangeNums("JC8", 1, 7, 3), "JC8001–JC8007"
        ),

        // 南汇线
        MetroTrainSeries(
            "NH-C", "市域C型 (南汇)", null, "南汇线", "#6D7682", "4节市域C型",
            "中车长春轨道客车", "2026", 160,
            "浦东机场直连临港滴水湖，160km/h市域快线",
            rangeNums("NH4", 1, 12, 3), "NH4001–NH4012"
        ),

        // 金山铁路 (在役主力 CRH6A)
        MetroTrainSeries(
            "CRH6A", "CRH6A", null, "金山铁路", "#5A6068", "8节市域动车组",
            "中车青岛四方", "2017", 160,
            "单侧三开门快起快停，上海南站–金山卫主力在役车型",
            rangeNums("CRH6A-", 420, 435, 4), "CRH6A-0420–0435"
        )
    )

    val lineNamesOrdered: List<String>
    val seriesByLine: Map<String, List<MetroTrainSeries>>
    private val exactLookup: Map<String, TrainLookupMatch>
    private val aliasLookup: Map<String, TrainLookupMatch>

    val totalTrainCount: Int get() = allSeries.sumOf { it.trainNumbers.size }

    init {
        val ordered = mutableListOf<String>()
        val grouped = LinkedHashMap<String, MutableList<MetroTrainSeries>>()
        val exact = HashMap<String, TrainLookupMatch>()
        val aliases = HashMap<String, TrainLookupMatch>()

        for (series in allSeries) {
            if (!grouped.containsKey(series.lineName)) ordered.add(series.lineName)
            grouped.getOrPut(series.lineName) { mutableListOf() }.add(series)

            for (num in series.trainNumbers) {
                val match = TrainLookupMatch(num, series)
                val upper = num.uppercase(Locale.US)
                exact[upper] = match

                if (upper.length == 4 && upper.all { it.isDigit() }) {
                    if (upper.startsWith("0")) aliases[upper.drop(1)] = match
                    val padded5 = upper.take(2) + "0" + upper.takeLast(2)
                    aliases[padded5] = match
                }
                if (upper.length == 5 && upper.all { it.isDigit() }) {
                    val seqPart = upper.takeLast(3)
                    if (seqPart.startsWith("0")) {
                        val short4 = upper.take(2) + seqPart.drop(1)
                        aliases[short4] = match
                        if (short4.startsWith("0")) aliases[short4.drop(1)] = match
                    }
                }
                if (upper.startsWith("CRH6A-")) {
                    val suffix = upper.removePrefix("CRH6A-")
                    aliases[suffix] = match
                    aliases["CRH6A$suffix"] = match
                }
                if (upper.startsWith("SMT-")) {
                    aliases["SMT" + upper.removePrefix("SMT-")] = match
                }
            }
        }
        lineNamesOrdered = ordered
        seriesByLine = grouped
        exactLookup = exact
        aliasLookup = aliases
    }

    fun lookup(rawInput: String): TrainLookupMatch? {
        val cleaned = rawInput.trim().uppercase(Locale.US).replace(" ", "")
        if (cleaned.isEmpty()) return null

        (exactLookup[cleaned] ?: aliasLookup[cleaned])?.let { return it }

        // 5/6-digit carriage number recognition (e.g. 11521 / 110521 -> 1152, 140251 -> 14025)
        if (cleaned.all { it.isDigit() } && (cleaned.length == 5 || cleaned.length == 6)) {
            val lastChar = cleaned.last()
            if (lastChar in '1'..'8') {
                val base = cleaned.dropLast(1)
                (exactLookup[base] ?: aliasLookup[base])?.let {
                    return TrainLookupMatch(it.trainNumber, it.series, matchedCarriageNumber = cleaned)
                }
                if (cleaned.length == 5) {
                    val zeroPrefixed = "0$base"
                    (exactLookup[zeroPrefixed] ?: aliasLookup[zeroPrefixed])?.let {
                        return TrainLookupMatch(it.trainNumber, it.series, matchedCarriageNumber = cleaned)
                    }
                }
            }
        }

        // Prefix-coded lines carriage number recognition (e.g. JC40011, JC400101, NH40012, T01051, CRH6A-042001)
        if (cleaned.length >= 6) {
            val lastChar = cleaned.last()
            if (lastChar in '1'..'8') {
                val drop1 = cleaned.dropLast(1)
                (exactLookup[drop1] ?: aliasLookup[drop1])?.let {
                    return TrainLookupMatch(it.trainNumber, it.series, matchedCarriageNumber = cleaned)
                }
            }
            val tail2 = cleaned.takeLast(2)
            val carIdx = tail2.toIntOrNull()
            if (carIdx != null && carIdx in 1..8 && tail2.startsWith("0")) {
                val drop2 = cleaned.dropLast(2)
                (exactLookup[drop2] ?: aliasLookup[drop2])?.let {
                    return TrainLookupMatch(it.trainNumber, it.series, matchedCarriageNumber = cleaned)
                }
            }
        }

        return null
    }

    fun search(rawQuery: String): Pair<TrainLookupMatch?, List<MetroTrainSeries>> {
        val q = rawQuery.trim().uppercase(Locale.US).replace(" ", "")
        if (q.isEmpty()) return null to emptyList()
        val exact = lookup(q)
        val matched = allSeries.filter { s ->
            s.modelCode.uppercase(Locale.US).contains(q) ||
                s.lineName.uppercase(Locale.US).contains(q) ||
                (s.legacyCode?.uppercase(Locale.US)?.contains(q) == true) ||
                s.manufacturer.uppercase(Locale.US).contains(q) ||
                s.rangeLabel.uppercase(Locale.US).contains(q) ||
                (exact?.series?.id == s.id)
        }
        return exact to matched
    }

    fun series(modelCode: String): MetroTrainSeries? =
        allSeries.firstOrNull { it.modelCode == modelCode || it.id == modelCode }

    fun lineVisual(lineName: String): Pair<Long, Boolean>? {
        val first = seriesByLine[lineName]?.firstOrNull() ?: return null
        return first.lineColorArgb to first.usesDarkForeground
    }

    private val bundledHeadAssetNames: Set<String> = setOf(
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
    )

    fun trainHeadAssetName(seriesId: String?, modelCode: String?, trainNumber: String?): String? {
        val cleanNum = trainNumber?.trim()?.uppercase(Locale.US).orEmpty()
        if (cleanNum == "0952") return "0952"
        if (cleanNum == "SMTC") return "SMTC"

        val candidates = listOfNotNull(seriesId, modelCode)
            .map { it.trim().uppercase(Locale.US) }
            .filter { it.isNotEmpty() }

        for (key in candidates) {
            when (key) {
                "03A02", "04A02" -> return "03A02_04A02"
                "APM300" -> return "T01"
                "TR-08" -> return "SMT"
                "CCD2031-4", "CCD2031-8", "CCD2031 (4编)", "CCD2031 (8编)", "NH-C", "市域C型 (南汇)" -> return "JC4001"
                "CRH6A" -> return "CRH6A"
                else -> if (key in bundledHeadAssetNames) return key
            }
        }
        return null
    }

    fun naturalCompare(a: String, b: String): Int {
        var i = 0
        var j = 0
        while (i < a.length && j < b.length) {
            val ca = a[i]
            val cb = b[j]
            if (ca.isDigit() && cb.isDigit()) {
                var iEnd = i
                while (iEnd < a.length && a[iEnd].isDigit()) iEnd++
                var jEnd = j
                while (jEnd < b.length && b[jEnd].isDigit()) jEnd++
                val na = a.substring(i, iEnd).toLongOrNull() ?: 0L
                val nb = b.substring(j, jEnd).toLongOrNull() ?: 0L
                if (na != nb) return na.compareTo(nb)
                if ((iEnd - i) != (jEnd - j)) return (iEnd - i).compareTo(jEnd - j)
                i = iEnd
                j = jEnd
            } else {
                val cmp = ca.uppercaseChar().compareTo(cb.uppercaseChar())
                if (cmp != 0) return cmp
                i++
                j++
            }
        }
        return a.length.compareTo(b.length)
    }
}
