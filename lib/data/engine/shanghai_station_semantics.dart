// 上海轨道交通 415 站显式城市语义图谱与时空潮汐先验（100% 离线静态表）：
// - 为核心车站提供显式语义类别与人类可读标签（如「南京东路 · 商业街 / 外滩」「虹桥火车站 · 高铁枢纽」「张江高科 · 科创园区」）；
// - 同时服务于：
//   1) 选站搜索（支持直接搜「火车站」「机场」「商业街」「CBD」「大学」「医院」「乐园」等语义关键词）；
//   2) 2D 路网图选中车站浮卡展示地标语义徽章；
//   3) AMIE-Apex 冷启动与未去过新站探索尾部的时空潮汐 + 个人长期业态偏好调制（严格守恒已见站总概率质量）。

import 'dart:typed_data';

import 'local_destination_ranker.dart' show isHolidayEve, isHolidayReturnDay, shanghaiClock, workingDay;

enum StationSemanticKind {
  hub('hub', '交通枢纽'),
  commercial('commercial', '商业街'),
  cbd('cbd', '金融商务'),
  tech('tech', '科创园区'),
  tourism('tourism', '文旅地标'),
  university('university', '高校科教'),
  medical('medical', '三甲医疗'),
  exhibition('exhibition', '会展场馆'),
  residential('residential', '大型居住区');

  const StationSemanticKind(this.raw, this.label);
  final String raw;
  final String label;
}

class StationSemanticInfo {
  const StationSemanticInfo({
    required this.primary,
    required this.summary,
    this.secondary,
    this.weight = 0.85,
    this.keywords = const [],
  });

  final StationSemanticKind primary;
  final StationSemanticKind? secondary;
  final String summary;
  final double weight;
  final List<String> keywords;

  String get badgeText => primary.label;
  String get fullLabel => '${primary.label} · $summary';

  bool hasKind(StationSemanticKind k) => primary == k || secondary == k;

  bool matchesQuery(String lowerQuery) {
    if (lowerQuery.isEmpty) return false;
    if (primary.label.toLowerCase().contains(lowerQuery)) return true;
    if (secondary != null && secondary!.label.toLowerCase().contains(lowerQuery)) return true;
    if (summary.toLowerCase().contains(lowerQuery)) return true;
    return keywords.any((kw) => kw.toLowerCase().contains(lowerQuery));
  }
}

abstract final class ShanghaiStationSemantics {
  /// 上海核心车站显式语义知识库（覆盖交通枢纽、商业街、CBD、科创园、文旅地标、高校、医疗、会展与大型居住区）
  static const Map<String, StationSemanticInfo> stations = {
    // ── 对外交通大枢纽（火车站 / 国际机场）──
    '虹桥火车站': StationSemanticInfo(
      primary: StationSemanticKind.hub,
      summary: '虹桥高铁站 · 综合交通枢纽',
      weight: 1.0,
      keywords: ['火车站', '高铁', '铁路', '枢纽', '虹桥'],
    ),
    '虹桥2号航站楼': StationSemanticInfo(
      primary: StationSemanticKind.hub,
      summary: '虹桥机场 T2 · 航空枢纽',
      weight: 0.92,
      keywords: ['机场', '航站楼', '飞机', '枢纽', '虹桥'],
    ),
    '虹桥1号航站楼': StationSemanticInfo(
      primary: StationSemanticKind.hub,
      summary: '虹桥机场 T1 · 航空枢纽',
      weight: 0.76,
      keywords: ['机场', '航站楼', '飞机', '枢纽'],
    ),
    '浦东1号2号航站楼': StationSemanticInfo(
      primary: StationSemanticKind.hub,
      summary: '浦东国际机场 · 国际航空枢纽',
      weight: 0.96,
      keywords: ['机场', '浦东机场', '航站楼', '飞机', '枢纽'],
    ),
    '上海火车站': StationSemanticInfo(
      primary: StationSemanticKind.hub,
      summary: '铁路上海站 · 中心城铁路枢纽',
      weight: 0.94,
      keywords: ['火车站', '铁路', '高铁', '枢纽'],
    ),
    '上海南站': StationSemanticInfo(
      primary: StationSemanticKind.hub,
      summary: '铁路上海南站 · 西南交通枢纽',
      weight: 0.88,
      keywords: ['火车站', '铁路', '金山铁路', '枢纽'],
    ),
    '上海西站': StationSemanticInfo(
      primary: StationSemanticKind.hub,
      summary: '铁路上海西站 · 城际枢纽',
      weight: 0.68,
      keywords: ['火车站', '铁路', '枢纽'],
    ),
    '上海松江站': StationSemanticInfo(
      primary: StationSemanticKind.hub,
      summary: '松江高铁枢纽 · 西南门户',
      weight: 0.72,
      keywords: ['火车站', '高铁', '铁路', '枢纽'],
    ),
    '龙阳路': StationSemanticInfo(
      primary: StationSemanticKind.hub,
      secondary: StationSemanticKind.exhibition,
      summary: '五线换乘 / 磁浮始发 / 新国际博览',
      weight: 0.82,
      keywords: ['磁浮', '枢纽', '浦东机场', '会展'],
    ),
    '世纪大道': StationSemanticInfo(
      primary: StationSemanticKind.cbd,
      secondary: StationSemanticKind.commercial,
      summary: '四线换乘核心 · 竹园商贸区',
      weight: 0.94,
      keywords: ['换乘', 'CBD', '商圈', '写字楼'],
    ),

    // ── 核心商业街与城市商圈 ──
    '南京东路': StationSemanticInfo(
      primary: StationSemanticKind.commercial,
      secondary: StationSemanticKind.tourism,
      summary: '南京路步行街 · 外滩核心商圈',
      weight: 0.98,
      keywords: ['商业街', '步行街', '外滩', '商圈', '购物', '逛街'],
    ),
    '人民广场': StationSemanticInfo(
      primary: StationSemanticKind.commercial,
      secondary: StationSemanticKind.tourism,
      summary: '城市中心 · 南京路西端 / 博物馆',
      weight: 0.96,
      keywords: ['市中心', '商业街', '商圈', '博物馆', '广场'],
    ),
    '南京西路': StationSemanticInfo(
      primary: StationSemanticKind.commercial,
      secondary: StationSemanticKind.cbd,
      summary: '南京西路高端商业街 · 太古汇 / 恒隆',
      weight: 0.94,
      keywords: ['商业街', '商圈', 'CBD', '写字楼', '购物'],
    ),
    '静安寺': StationSemanticInfo(
      primary: StationSemanticKind.commercial,
      secondary: StationSemanticKind.cbd,
      summary: '静安寺核心商圈 · 久光 / 嘉里中心',
      weight: 0.95,
      keywords: ['商圈', 'CBD', '商业街', '写字楼', '购物'],
    ),
    '徐家汇': StationSemanticInfo(
      primary: StationSemanticKind.commercial,
      secondary: StationSemanticKind.cbd,
      summary: '徐家汇城市副中心 · 港汇 / 美罗城',
      weight: 0.94,
      keywords: ['商圈', '商业街', '购物', 'CBD', '美罗城'],
    ),
    '陕西南路': StationSemanticInfo(
      primary: StationSemanticKind.commercial,
      secondary: StationSemanticKind.cbd,
      summary: '淮海中路商业街 · 环贸 iapm',
      weight: 0.90,
      keywords: ['商业街', '淮海路', '商圈', '购物', 'iapm'],
    ),
    '淮海中路': StationSemanticInfo(
      primary: StationSemanticKind.commercial,
      secondary: StationSemanticKind.tourism,
      summary: '淮海中路时尚商业街',
      weight: 0.88,
      keywords: ['商业街', '淮海路', '商圈', '逛街'],
    ),
    '一大会址·黄陂南路': StationSemanticInfo(
      primary: StationSemanticKind.commercial,
      secondary: StationSemanticKind.cbd,
      summary: '淮海路东段 · K11 / 香港广场',
      weight: 0.88,
      keywords: ['商业街', '淮海路', '商圈', 'CBD', 'K11'],
    ),
    '一大会址·新天地': StationSemanticInfo(
      primary: StationSemanticKind.commercial,
      secondary: StationSemanticKind.tourism,
      summary: '新天地时尚街区 · 石库门文旅',
      weight: 0.92,
      keywords: ['商业街', '新天地', '文旅', '逛街', '商圈'],
    ),
    '中山公园': StationSemanticInfo(
      primary: StationSemanticKind.commercial,
      secondary: StationSemanticKind.cbd,
      summary: '中山公园商圈 · 龙之梦 / 长宁来福士',
      weight: 0.86,
      keywords: ['商圈', '购物', '商业街', 'CBD'],
    ),
    '五角场': StationSemanticInfo(
      primary: StationSemanticKind.commercial,
      secondary: StationSemanticKind.university,
      summary: '五角场城市副中心 · 合生汇 / 万达',
      weight: 0.86,
      keywords: ['商圈', '商业街', '高校', '合生汇'],
    ),
    '金沙江路': StationSemanticInfo(
      primary: StationSemanticKind.commercial,
      secondary: StationSemanticKind.university,
      summary: '月星环球港商圈 · 华师大片区',
      weight: 0.82,
      keywords: ['商圈', '环球港', '购物', '大学'],
    ),
    '打浦桥': StationSemanticInfo(
      primary: StationSemanticKind.commercial,
      secondary: StationSemanticKind.medical,
      summary: '田子坊 / 日月光商圈 · 近瑞金医院',
      weight: 0.84,
      keywords: ['商圈', '商业街', '田子坊', '医院', '瑞金'],
    ),
    '常熟路': StationSemanticInfo(
      primary: StationSemanticKind.commercial,
      secondary: StationSemanticKind.tourism,
      summary: '衡复历史风貌街区 · 安福路 / 巨鹿路',
      weight: 0.82,
      keywords: ['商业街', '梧桐区', 'Citywalk', '街区'],
    ),
    '北外滩来福士': StationSemanticInfo(
      primary: StationSemanticKind.commercial,
      secondary: StationSemanticKind.cbd,
      summary: '北外滩滨江商圈',
      weight: 0.78,
      keywords: ['商圈', '北外滩', 'CBD'],
    ),
    '提篮桥': StationSemanticInfo(
      primary: StationSemanticKind.cbd,
      secondary: StationSemanticKind.commercial,
      summary: '北外滩核心商务区 · 来福士',
      weight: 0.78,
      keywords: ['北外滩', 'CBD', '写字楼', '商圈'],
    ),
    '国际客运中心': StationSemanticInfo(
      primary: StationSemanticKind.cbd,
      secondary: StationSemanticKind.tourism,
      summary: '北外滩滨江 · 白玉兰广场',
      weight: 0.80,
      keywords: ['北外滩', 'CBD', '江景', '写字楼'],
    ),

    // ── 金融 CBD 与科创产业园区 ──
    '陆家嘴': StationSemanticInfo(
      primary: StationSemanticKind.cbd,
      secondary: StationSemanticKind.tourism,
      summary: '陆家嘴国际金融城 · 东方明珠 / 三件套',
      weight: 1.0,
      keywords: ['CBD', '金融', '写字楼', '东方明珠', '外滩', '地标'],
    ),
    '东昌路': StationSemanticInfo(
      primary: StationSemanticKind.cbd,
      summary: '陆家嘴南片区 · 写字楼群',
      weight: 0.78,
      keywords: ['CBD', '写字楼', '金融'],
    ),
    '商城路': StationSemanticInfo(
      primary: StationSemanticKind.commercial,
      secondary: StationSemanticKind.cbd,
      summary: '第一八佰伴商圈 · 陆家嘴商务',
      weight: 0.80,
      keywords: ['商圈', 'CBD', '八佰伴', '写字楼'],
    ),
    '张江高科': StationSemanticInfo(
      primary: StationSemanticKind.tech,
      summary: '张江科学城核心 · 集成电路与互联网园',
      weight: 0.96,
      keywords: ['科创', '科技园', '张江', '互联网', '芯片', '公司'],
    ),
    '金科路': StationSemanticInfo(
      primary: StationSemanticKind.tech,
      secondary: StationSemanticKind.commercial,
      summary: '张江中区 · 长泰广场 / 汇智商圈',
      weight: 0.88,
      keywords: ['科创', '科技园', '张江', '商圈', '公司'],
    ),
    '广兰路': StationSemanticInfo(
      primary: StationSemanticKind.tech,
      summary: '张江东区 · 软件与研发园区',
      weight: 0.82,
      keywords: ['科创', '科技园', '张江', '软件园'],
    ),
    '漕河泾开发区': StationSemanticInfo(
      primary: StationSemanticKind.tech,
      summary: '漕河泾高新技术园区 · 互联网与游戏总部',
      weight: 0.95,
      keywords: ['科创', '科技园', '漕河泾', '游戏', '互联网', '公司'],
    ),
    '宜山路': StationSemanticInfo(
      primary: StationSemanticKind.cbd,
      secondary: StationSemanticKind.medical,
      summary: '三线换乘 · 徐汇商务 / 近第六人民医院',
      weight: 0.84,
      keywords: ['CBD', '写字楼', '医院', '换乘'],
    ),
    '桂林路': StationSemanticInfo(
      primary: StationSemanticKind.tech,
      summary: '漕河泾西区 · 科技办公园',
      weight: 0.78,
      keywords: ['科创', '科技园', '漕河泾', '写字楼'],
    ),
    '淞虹路': StationSemanticInfo(
      primary: StationSemanticKind.tech,
      summary: '虹桥临空经济园区 · 互联网总部',
      weight: 0.82,
      keywords: ['科创', '临空', '科技园', '写字楼', '公司'],
    ),
    '东方体育中心': StationSemanticInfo(
      primary: StationSemanticKind.cbd,
      secondary: StationSemanticKind.exhibition,
      summary: '前滩国际商务区 · 太古里 / 体育场馆',
      weight: 0.88,
      keywords: ['前滩', 'CBD', '太古里', '商圈', '体育', '演唱会'],
    ),
    '紫竹高新区': StationSemanticInfo(
      primary: StationSemanticKind.tech,
      secondary: StationSemanticKind.university,
      summary: '紫竹国家高新区 · 近交大/华师大闵行',
      weight: 0.80,
      keywords: ['科创', '科技园', '大学', '高校', '闵行'],
    ),
    '西岑': StationSemanticInfo(
      primary: StationSemanticKind.tech,
      summary: '西岑科创中心 · 华为练秋湖研发中心',
      weight: 0.78,
      keywords: ['科创', '研发', '华为', '科技园'],
    ),
    '汉中路': StationSemanticInfo(
      primary: StationSemanticKind.cbd,
      summary: '苏河湾商务区 · 三线换乘',
      weight: 0.76,
      keywords: ['CBD', '写字楼', '苏河湾'],
    ),

    // ── 文旅地标与休闲景点 ──
    '迪士尼': StationSemanticInfo(
      primary: StationSemanticKind.tourism,
      summary: '上海迪士尼度假区 · 主题乐园',
      weight: 1.0,
      keywords: ['乐园', '游乐园', '旅游', '景点', '文旅', '度假'],
    ),
    '豫园': StationSemanticInfo(
      primary: StationSemanticKind.tourism,
      secondary: StationSemanticKind.commercial,
      summary: '城隍庙 / 豫园老城厢 · 传统文旅街区',
      weight: 0.94,
      keywords: ['旅游', '景点', '城隍庙', '商业街', '老街', '文旅'],
    ),
    '朱家角': StationSemanticInfo(
      primary: StationSemanticKind.tourism,
      summary: '朱家角江南水乡古镇',
      weight: 0.84,
      keywords: ['古镇', '旅游', '景点', '水乡', '文旅'],
    ),
    '滴水湖': StationSemanticInfo(
      primary: StationSemanticKind.tourism,
      summary: '临港滴水湖 · 天文馆 / 观海公园',
      weight: 0.86,
      keywords: ['旅游', '湖', '天文馆', '临港', '海边', '景点'],
    ),
    '七宝': StationSemanticInfo(
      primary: StationSemanticKind.tourism,
      secondary: StationSemanticKind.commercial,
      summary: '七宝老街 · 万科/宝龙商圈',
      weight: 0.80,
      keywords: ['古镇', '老街', '商圈', '旅游'],
    ),
    '上海科技馆': StationSemanticInfo(
      primary: StationSemanticKind.tourism,
      summary: '上海科技馆 · 世纪广场文旅区',
      weight: 0.82,
      keywords: ['科技馆', '博物馆', '景点', '亲子', '旅游'],
    ),
    '世纪公园': StationSemanticInfo(
      primary: StationSemanticKind.tourism,
      summary: '世纪公园 · 浦东大型城市生态公园',
      weight: 0.78,
      keywords: ['公园', '休闲', '露营', '跑步'],
    ),
    '中华艺术宫': StationSemanticInfo(
      primary: StationSemanticKind.tourism,
      secondary: StationSemanticKind.exhibition,
      summary: '世博中国馆 · 梅赛德斯奔驰文化中心',
      weight: 0.84,
      keywords: ['演唱会', '艺术馆', '世博', '景点', '场馆'],
    ),
    '顾村公园': StationSemanticInfo(
      primary: StationSemanticKind.tourism,
      summary: '顾村公园 · 赏樱生态湿地',
      weight: 0.76,
      keywords: ['公园', '樱花', '休闲', '景点'],
    ),
    '龙华': StationSemanticInfo(
      primary: StationSemanticKind.tourism,
      secondary: StationSemanticKind.commercial,
      summary: '龙华寺 / 龙华会 · 徐汇滨江门户',
      weight: 0.78,
      keywords: ['龙华寺', '商圈', '滨江', '文旅'],
    ),
    '上海动物园': StationSemanticInfo(
      primary: StationSemanticKind.tourism,
      summary: '上海动物园 · 亲子休闲景点',
      weight: 0.74,
      keywords: ['动物园', '亲子', '景点', '公园'],
    ),
    '上海野生动物园': StationSemanticInfo(
      primary: StationSemanticKind.tourism,
      summary: '上海野生动物园 · 浦东度假景点',
      weight: 0.78,
      keywords: ['动物园', '亲子', '景点', '旅游'],
    ),

    // ── 会展与大型体育场馆 ──
    '国家会展中心': StationSemanticInfo(
      primary: StationSemanticKind.exhibition,
      summary: '国家会展中心 · 进博会主会场',
      weight: 0.90,
      keywords: ['会展', '展会', '进博会', '场馆'],
    ),
    '上海体育馆': StationSemanticInfo(
      primary: StationSemanticKind.exhibition,
      secondary: StationSemanticKind.commercial,
      summary: '徐家汇体育公园 · 演唱会与赛事中心',
      weight: 0.82,
      keywords: ['体育馆', '演唱会', '球赛', '场馆'],
    ),
    '上海体育场': StationSemanticInfo(
      primary: StationSemanticKind.exhibition,
      summary: '八万人体育场 · 大型赛事与演艺',
      weight: 0.82,
      keywords: ['体育场', '演唱会', '足球', '场馆'],
    ),
    '花木路': StationSemanticInfo(
      primary: StationSemanticKind.exhibition,
      summary: '上海新国际博览中心',
      weight: 0.78,
      keywords: ['会展', '展会', '博览中心'],
    ),

    // ── 高校科教片区 ──
    '松江大学城': StationSemanticInfo(
      primary: StationSemanticKind.university,
      summary: '松江大学城七校片区',
      weight: 0.96,
      keywords: ['大学', '高校', '学校', '大学城'],
    ),
    '同济大学': StationSemanticInfo(
      primary: StationSemanticKind.university,
      summary: '同济大学四平路校区',
      weight: 0.90,
      keywords: ['大学', '高校', '学校', '同济'],
    ),
    '复旦大学': StationSemanticInfo(
      primary: StationSemanticKind.university,
      summary: '复旦大学邯郸校区',
      weight: 0.90,
      keywords: ['大学', '高校', '学校', '复旦'],
    ),
    '交通大学': StationSemanticInfo(
      primary: StationSemanticKind.university,
      summary: '上海交大徐汇校区',
      weight: 0.88,
      keywords: ['大学', '高校', '学校', '交大'],
    ),
    '东川路': StationSemanticInfo(
      primary: StationSemanticKind.university,
      summary: '交大 / 华师大闵行校区门户',
      weight: 0.84,
      keywords: ['大学', '高校', '学校', '交大', '华师大'],
    ),
    '上海大学': StationSemanticInfo(
      primary: StationSemanticKind.university,
      summary: '上海大学宝山校区',
      weight: 0.84,
      keywords: ['大学', '高校', '学校', '上大'],
    ),
    '上海财经大学': StationSemanticInfo(
      primary: StationSemanticKind.university,
      summary: '上海财经大学国定路校区',
      weight: 0.82,
      keywords: ['大学', '高校', '学校', '上财'],
    ),
    '江湾体育场': StationSemanticInfo(
      primary: StationSemanticKind.university,
      secondary: StationSemanticKind.commercial,
      summary: '创智天地 · 复旦/财大周边商圈',
      weight: 0.78,
      keywords: ['大学', '商圈', '创智天地', '高校'],
    ),

    // ── 三甲医疗片区 ──
    '肇嘉浜路': StationSemanticInfo(
      primary: StationSemanticKind.medical,
      summary: '复旦大学附属中山医院片区',
      weight: 0.82,
      keywords: ['医院', '中山医院', '医疗', '看病'],
    ),
    '蓝村路': StationSemanticInfo(
      primary: StationSemanticKind.medical,
      summary: '仁济医院东院 / 儿童医学中心',
      weight: 0.78,
      keywords: ['医院', '仁济', '医疗', '看病'],
    ),
    '嘉善路': StationSemanticInfo(
      primary: StationSemanticKind.medical,
      secondary: StationSemanticKind.commercial,
      summary: '瑞金 / 肿瘤医院周边 · 文化生活街区',
      weight: 0.76,
      keywords: ['医院', '医疗', '商圈'],
    ),

    // ── 大型居住与新城门户 ──
    '莘庄': StationSemanticInfo(
      primary: StationSemanticKind.residential,
      secondary: StationSemanticKind.commercial,
      summary: '西南居住与换乘大枢纽 · 仲盛/凯德',
      weight: 0.82,
      keywords: ['居住区', '住宅', '换乘', '商圈'],
    ),
    '九亭': StationSemanticInfo(
      primary: StationSemanticKind.residential,
      summary: '松江大型通勤居住区',
      weight: 0.75,
      keywords: ['居住区', '住宅', '通勤'],
    ),
    '泗泾': StationSemanticInfo(
      primary: StationSemanticKind.residential,
      summary: '松江大型居住社区',
      weight: 0.74,
      keywords: ['居住区', '住宅'],
    ),
    '曹路': StationSemanticInfo(
      primary: StationSemanticKind.residential,
      summary: '浦东曹路大型居住社区',
      weight: 0.70,
      keywords: ['居住区', '住宅'],
    ),
    '航头': StationSemanticInfo(
      primary: StationSemanticKind.residential,
      summary: '浦东南部居住门户',
      weight: 0.68,
      keywords: ['居住区', '住宅'],
    ),
    '周浦': StationSemanticInfo(
      primary: StationSemanticKind.residential,
      secondary: StationSemanticKind.commercial,
      summary: '浦东周浦居住与万达商圈',
      weight: 0.72,
      keywords: ['居住区', '商圈'],
    ),
    '美兰湖': StationSemanticInfo(
      primary: StationSemanticKind.residential,
      secondary: StationSemanticKind.tourism,
      summary: '宝山罗店居住与湖畔休闲区',
      weight: 0.70,
      keywords: ['居住区', '公园', '休闲'],
    ),
    '奉贤新城': StationSemanticInfo(
      primary: StationSemanticKind.residential,
      summary: '奉贤新城核心区 · 上海之鱼',
      weight: 0.72,
      keywords: ['居住区', '新城'],
    ),
    '嘉定新城': StationSemanticInfo(
      primary: StationSemanticKind.residential,
      secondary: StationSemanticKind.commercial,
      summary: '嘉定新城中心 · 远香湖 / 保利大剧院',
      weight: 0.74,
      keywords: ['居住区', '新城', '商圈'],
    ),
  };

  /// 查询某车站的显式语义信息（如无静态条目，可由调用方根据换乘数做兜底展示）
  static StationSemanticInfo? of(String stationName) => stations[stationName];

  /// 语义检索：支持输入「商业街」「火车站」「机场」「CBD」「医院」「大学」「乐园」等找到对应上海车站
  static List<String> searchBySemantics(String rawQuery) {
    final q = rawQuery.trim().toLowerCase().replaceAll(' ', '');
    if (q.length < 2) return const [];
    final hits = <(String, double)>[];
    stations.forEach((name, info) {
      if (info.matchesQuery(q)) hits.add((name, info.weight));
    });
    hits.sort((a, b) => b.$2.compareTo(a.$2));
    return [for (final h in hits) h.$1];
  }

  /// 对未去过站点或冷启动探索分布施加有界、平滑的时空语义 + 个人长期业态偏好调制，
  /// 严格保持概率单纯形归一化且不改变已见常去站的相对排序与总质量。
  static Float32List modulateExploration({
    required Float32List probs,
    required List<String> stationNames,
    required int originId,
    required int nowMs,
    required Set<String> visitedStations,
    required bool isColdStart,
    Map<String, double> longTermKindAffinity = const {},
  }) {
    final dt = shanghaiClock(nowMs);
    final work = workingDay(dt);
    final eve = isHolidayEve(dt);
    final ret = isHolidayReturnDay(dt);
    final minOfDay = dt.hour * 60 + dt.minute;

    final morningCommute = work && minOfDay >= 390 && minOfDay <= 600; // 06:30–10:00
    final leisureWindow = (!work && minOfDay >= 570 && minOfDay <= 1230) || (work && minOfDay >= 1080 && minOfDay <= 1290);
    final campusWindow = (!work && dt.weekday == DateTime.sunday && dt.hour >= 15 && dt.hour <= 21) || morningCommute;
    final hasAffinity = longTermKindAffinity.isNotEmpty;

    if (!eve && !ret && !morningCommute && !leisureWindow && !campusWindow && !hasAffinity) return probs;

    final scale = isColdStart ? 1.0 : 0.55;
    final n = probs.length;
    final out = Float32List(n);
    var visitedMass = 0.0;
    var unseenOrigMass = 0.0;
    var unseenModMass = 0.0;

    for (var s = 0; s < n; s++) {
      if (s == originId) continue;
      final p = probs[s].toDouble();
      if (p <= 0) continue;
      final name = stationNames[s];
      final touch = isColdStart || !visitedStations.contains(name);
      if (!touch) {
        out[s] = p;
        visitedMass += p;
      } else {
        final info = stations[name];
        var boost = 0.0;
        if (info != null) {
          final w = info.weight;
          if ((eve || ret) && info.hasKind(StationSemanticKind.hub)) {
            boost += (eve ? 0.36 : 0.30) * w;
          }
          if (morningCommute && (info.hasKind(StationSemanticKind.cbd) || info.hasKind(StationSemanticKind.tech))) {
            boost += 0.24 * w;
          }
          if (leisureWindow && (info.hasKind(StationSemanticKind.commercial) || info.hasKind(StationSemanticKind.tourism))) {
            boost += (work ? 0.14 : 0.28) * w;
          }
          if (campusWindow && info.hasKind(StationSemanticKind.university)) {
            boost += 0.14 * w;
          }
          // 融合用户长期记忆中的个人业态偏好（例如常逛商业街 / 常跑交通枢纽 / 常去科创园）
          if (hasAffinity) {
            final a1 = longTermKindAffinity[info.primary.raw] ?? 0.0;
            final a2 = info.secondary == null ? 0.0 : (longTermKindAffinity[info.secondary!.raw] ?? 0.0) * 0.5;
            boost += (0.18 * (a1 + a2) * w).clamp(0.0, 0.18);
          }
        }
        final mul = 1.0 + (boost * scale).clamp(0.0, isColdStart ? 0.42 : 0.24);
        final v = p * mul;
        out[s] = v;
        unseenOrigMass += p;
        unseenModMass += v;
      }
    }

    if (unseenModMass > 1e-12) {
      final targetUnseen = isColdStart ? 1.0 : (1.0 - visitedMass).clamp(0.0, 1.0);
      final renorm = targetUnseen / unseenModMass;
      for (var s = 0; s < n; s++) {
        if (s == originId) continue;
        if (isColdStart || !visitedStations.contains(stationNames[s])) {
          out[s] *= renorm;
        }
      }
    } else if (unseenOrigMass == 0.0) {
      return probs;
    }
    return out;
  }

  /// 当前时空语义窗口的简短可读标签（供 AMIE Observatory 观测展示）
  static String? activeContextTag(int nowMs) {
    final dt = shanghaiClock(nowMs);
    final work = workingDay(dt);
    if (isHolidayEve(dt)) return '长假前夜 · 枢纽潮汐';
    if (isHolidayReturnDay(dt)) return '长假返程 · 枢纽潮汐';
    final minOfDay = dt.hour * 60 + dt.minute;
    if (work && minOfDay >= 390 && minOfDay <= 600) return '工作日早高峰 · CBD/科创';
    if (!work && minOfDay >= 570 && minOfDay <= 1230) return '周末/假日 · 商业街/文旅';
    return null;
  }
}
