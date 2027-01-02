// 上海轨道交通真实小科普与细节知识库：自然融入首页、线路页、票价页与车型详情。

class MetroTriviaItem {
  const MetroTriviaItem({required this.tag, required this.title, required this.body});
  final String tag;
  final String title;
  final String body;
}

abstract final class MetroTrivia {
  /// 首页「轨交小百科」轮换知识库（100% 离线，涵盖车型、线路、换乘与票务机制）。
  static const items = <MetroTriviaItem>[
    MetroTriviaItem(
      tag: '车型密码',
      title: '车号 01A05 是怎么命名的？',
      body: '前两位「01」代表 1 号线，中间字母「A」表示宽度 3.0 米的宽体 A 型车（C 型为 2.35–2.6 米），末尾「05」则是该线第 5 批次采购的列车。',
    ),
    MetroTriviaItem(
      tag: '编组科普',
      title: '参数里的 6M2T 是什么意思？',
      body: 'M 代表带牵引电机的动车（Motor），T 代表无动力拖车（Trailer）。6M2T 即 8 节编组中 6 节动力、2 节拖车，爬坡和高峰加速更从容。',
    ),
    MetroTriviaItem(
      tag: '换乘技巧',
      title: '5 座虚拟换乘站怎么省钱？',
      body: '上海火车站、南京西路、虹桥2号航站楼、长清路、曹杨路支持 30 分钟内出站换乘连续计费；持电子计次票同样仅扣 1 次，不会重复扣次。',
    ),
    MetroTriviaItem(
      tag: '线路冷知识',
      title: '3 号线与 4 号线为什么会共线？',
      body: '宝山路至虹桥路共 9 站由 3、4 号线共用轨道与站台，乘车时可看站台吊牌与车身腰带色：明黄是 3 号线，深紫是环线 4 号线。',
    ),
    MetroTriviaItem(
      tag: '全自动运行',
      title: '14、15、18 号线为何能看隧道前方？',
      body: '这些线路采用最高等级 GoA4 全自动无人驾驶系统，取消封闭驾驶室，列车首尾开放全景玻璃窗，通勤也能享受「司机视角」。',
    ),
    MetroTriviaItem(
      tag: '路网之最',
      title: '全国第一条跨省地铁就在上海',
      body: '11 号线北段西延至江苏昆山花桥，全长超 82 公里，并可在花桥站与苏州轨交 11 号线无缝换乘，串联沪苏双城。',
    ),
    MetroTriviaItem(
      tag: '市域铁',
      title: '机场联络线为何速度这么快？',
      body: '市域机场线采用 160 km/h 市域 C 型动车组，站间距大且全封闭快速运行，虹桥2号航站楼直达浦东1号2号航站楼约 40 分钟。',
    ),
    MetroTriviaItem(
      tag: '特色车型',
      title: '16 号线的横向座椅与大站车',
      body: '面向临港长距离通勤，16 号线早期引入类似高铁的横向座椅布局，并开行「站站停 / 大站车 / 直达车」多种快慢车组合。',
    ),
    MetroTriviaItem(
      tag: '票务机制',
      title: '公交换乘立减怎么和 9 折叠加？',
      body: '持同一交通卡或随申码，120 分钟内公交↔地铁换乘后段立减 1 元；前段公交转地铁的 1 元优惠先抵扣票价，剩余实付仍计入当月满 90 元 9 折累计。',
    ),
    MetroTriviaItem(
      tag: '胶轮系统',
      title: '浦江线为什么没有钢轨声？',
      body: '浦江线是上海首条胶轮路轨全自动旅客捷运系统（APM），使用充气橡胶轮胎行驶在专用导向轨上，转弯半径小、运行噪声更低。',
    ),
    MetroTriviaItem(
      tag: '同台换乘',
      title: '上海这些站下车走几步就能换乘',
      body: '东方体育中心（6/8/11 号线）、虹桥火车站（2/10 号线）、龙阳路等枢纽采用同站台或短通道设计，大幅缩短高峰换乘步行时间。',
    ),
    MetroTriviaItem(
      tag: '轨交起点',
      title: '上海地铁的第一段路在哪里？',
      body: '1993 年 5 月，1 号线锦江乐园至徐家汇段率先试运营，仅 5 座车站、6.6 公里；如今申通全网已扩展至 24 条线、超 890 公里。',
    ),
    MetroTriviaItem(
      tag: '牵引电音',
      title: '地铁起步时为什么会“唱歌”？',
      body: '那段有节奏的升降调来自牵引逆变器（VVVF IGBT）的脉宽调制频率变化：西门子沉稳厚重、阿尔斯通清脆阶梯、日立细腻高频、庞巴迪圆润连贯，资深车迷闭眼听声就能辨认车型。',
    ),
    MetroTriviaItem(
      tag: '车门工艺',
      title: '内藏门、外置滑轨门和塞拉门有啥区别？',
      body: '内藏门滑入车体夹层最常见；外置滑轨门（如 01A05/02A02）挂在车厢外侧更省空间；塞拉门（如 16 号线、市域机场线）关门时紧压胶条，120–160 km/h 隔音与抗耳压性能媲美高铁。',
    ),
    MetroTriviaItem(
      tag: '车型尺寸',
      title: 'A 型、C 型和市域 C 型车到底差多少？',
      body: 'A 型车宽 3.0 米（8 节满载约 3,100 人），是 1/2/14 号线骨干；C 型车宽 2.35–2.6 米（5/6/8 号线），转弯半径小；市域 C 型车宽达 3.3 米，内部空间接近复兴号动车组。',
    ),
    MetroTriviaItem(
      tag: '供电奥秘',
      title: '16、17 号线车顶为什么没有“大辫子”？',
      body: '这两条市域快线采用 DC 1500V 第三轨接触受流，集电靴在转向架侧下方紧贴供电轨取电，车顶光洁无受电弓，高速高架段风阻与风噪更低、视野更通透。',
    ),
    MetroTriviaItem(
      tag: '编组奇观',
      title: '为什么 8 号线是罕见的 7 节编组？',
      body: '8 号线最初按 6 节 C 型设计，但杨浦至浦江镇客流井喷；为在现有站台长度极限内榨干运能，后续增购车（08C02–04）破例采用 7 节（5M2T）编组，形成独特的 6/7 节混跑。',
    ),
    MetroTriviaItem(
      tag: '转会明星',
      title: '9 号线 09A01 曾是 1 号线的“胖头鱼”',
      body: '0901–0910 原为 2004 年 1 号线购入的庞巴迪鼓型车（原 AC04），2007 年整批调拨改涂淡蓝支援 9 号线开通，至今仍是上海地铁唯一的鼓型车体。',
    ),
    MetroTriviaItem(
      tag: '扩编历史',
      title: '广兰路“4 换 8”为什么成为历史？',
      body: '早期 2 号线东延伸段使用 4 节编组（02A04），所有乘客须在广兰路下车换 8 节车；2019 年所有 4 编列车全部加挂 4 节中间车完成“4 改 8”，实现虹桥直通浦东机场。',
    ),
    MetroTriviaItem(
      tag: '乘车攻略',
      title: '夏天怕冷？认准「强冷 / 弱冷」车厢',
      body: '上海地铁多数新批次列车（如 14/15/18 号线及 01A07/02A05 等）已实施分区控温，通常列车首尾车厢偏弱冷、中间车厢偏强冷，候车时看站台立柱或车门上方 LCD 即可对号入座。',
    ),
  ];

  /// 5 座支持 30 分钟出站虚拟换乘的车站。
  static const virtualTransferStations = <String>{'上海火车站', '南京西路', '虹桥2号航站楼', '长清路', '曹杨路'};

  /// 24 条线路的一句话地道小科普（用于线路打卡页顶卡）。
  static const lineFacts = <String, String>{
    '1号线': '1993 年开通的上海轨交元老，南北主干，全线采用 8 节 A 型大编组。',
    '2号线': '横贯浦西与浦东的黄金动脉，一线直连虹桥与浦东两大国际机场。',
    '3号线': '高架明珠线，宝山路至虹桥路区段与 4 号线共线运营。',
    '4号线': '上海唯一环线，串联中心城区主要枢纽并分担多线客流。',
    '5号线': '奉贤与闵行南北走廊，在东川路站分叉为奉贤新城与闵行开发区支线。',
    '6号线': '浦东纵向加密线，采用 4 节 C 型编组，高峰发车间隔极密。',
    '7号线': '纵贯宝山、静安与浦东世博园片区的橙色主力线。',
    '8号线': '串联杨浦、人民广场与浦江镇的高客流大通道，采用 6/7 节混跑 C 型车。',
    '9号线': '连接松江大学城、徐家汇与浦东曹路的西南—东北走廊。',
    '10号线': '上海首条全自动无人驾驶（GoA4）线路，龙溪路站分岔通往航中路与虹桥枢纽。',
    '11号线': '国内首条跨省市地铁，西延至昆山花桥并可换乘苏州轨交 11 号线。',
    '12号线': '全网「换乘之王」，几乎与所有中心城区线路均有换乘节点。',
    '13号线': '贯穿静安、新天地、世博与张江的粉红走廊。',
    '14号线': '全自动无人驾驶 8 节 A 型大运量骨干线，缓解 2 号线中心段压力。',
    '15号线': '浦西西部南北大动脉，全线 GoA4 全自动运行，串联多所高校与科技园。',
    '16号线': '通往滴水湖的市域快线，开行普通车、大站车与直达车三种模式。',
    '17号线': '青浦东西向骨干线，高架段视野开阔，西端直抵西岑华为练秋湖片区。',
    '18号线': '全自动无人驾驶南北线，连接宝山、杨浦与浦东航头。',
    '浦江线': '全自动胶轮 APM 捷运系统，橡胶轮胎行驶，安静灵活。',
    '磁浮线': '全球首条商业运营高速磁浮示范线，龙阳路至浦东机场仅约 8 分钟。',
    '机场联络线': '最高时速 160 km/h 的市域快速铁路，约 40 分钟直连虹桥与浦东两场。',
    '南汇线': '连接浦东枢纽与临港新片区的市域快速轨道交通走廊。',
    '22号线': '原崇明线，以超大直径盾构穿越长江南北港连通崇明岛。',
    '金山铁路': '国内首条公交化运营市域铁路，CRH6A 动车组最高时速 160 km/h。',
  };

  /// 根据车型代码与编组自动生成一段车型编号解读小科普。
  static String decodeModelTip(String modelCode, String formation) {
    final m = RegExp(r'^(\d{2})([A-C])(\d{2})').firstMatch(modelCode.toUpperCase());
    if (m != null) {
      final lineNum = int.tryParse(m.group(1)!) ?? 0;
      final type = m.group(2)!;
      final batch = int.tryParse(m.group(3)!) ?? 0;
      final widthDesc = switch (type) {
        'A' => 'A型宽体车（车宽 3.0m，载客量最大）',
        'B' => 'B型中运量车（车宽 2.8m）',
        _ => 'C型紧凑车（车宽 2.35–2.6m，适应小半径弯道）',
      };
      final mt = RegExp(r'(\d+)M(\d+)T').firstMatch(formation);
      final mtDesc = mt != null ? '；${mt.group(1)} 节动车 + ${mt.group(2)} 节拖车' : '';
      return '编号解读：$lineNum 号线第 $batch 批购置 · $widthDesc$mtDesc。';
    }
    if (modelCode.startsWith('CRH') || modelCode.startsWith('JC')) {
      return '市域铁路动车组编组，采用国铁制式供电与高速转向架，兼顾大站快跑与公交化刷卡乘车。';
    }
    if (modelCode.startsWith('SMT')) {
      return '常导高速磁浮列车，无轮轨机械接触，依靠电磁悬浮与直线同步电机驱动。';
    }
    if (modelCode.startsWith('T')) {
      return '胶轮路轨全自动捷运（APM）列车，采用充气橡胶轮胎与中央导向轨运行。';
    }
    return '上海轨道交通在役特色车型，编组配置为 $formation。';
  }

  /// 生成单个车型的结构化技术档案（供电制式、车体规格、自动驾驶等级与车迷看点）。
  static ({String power, String body, String driving, String spotting}) modelTechProfile({
    required String modelCode,
    required String lineName,
    required String formation,
    required int maxSpeedKmh,
    required String introYear,
  }) {
    final code = modelCode.toUpperCase();
    final isGoA4 = const {'10号线', '14号线', '15号线', '18号线', '浦江线', '22号线'}.contains(lineName);
    final isThirdRail = const {'16号线', '17号线'}.contains(lineName);

    final String power;
    if (code.startsWith('SMT')) {
      power = '常导电磁悬浮 · 直线同步电机';
    } else if (code.startsWith('CRH') || code.startsWith('JC')) {
      power = 'AC 25kV 50Hz 铁路接触网';
    } else if (code.startsWith('T')) {
      power = 'DC 750V 胶轮中央导向轨供电';
    } else if (isThirdRail) {
      power = 'DC 1500V 第三轨接触受流';
    } else {
      power = 'DC 1500V 架空接触网受电弓';
    }

    final String body;
    if (code.contains('A') && !code.startsWith('CRH')) {
      body = 'A 型宽体铝合金车体（宽 3.0m）';
    } else if (code.contains('C') && !code.startsWith('CRH') && !code.startsWith('JC')) {
      body = 'C 型紧凑铝合金车体（宽 2.35–2.6m）';
    } else if (code.startsWith('CRH') || code.startsWith('JC')) {
      body = '市域动车组流线车体（宽 3.3m）';
    } else if (code.startsWith('SMT')) {
      body = '轻量化高速磁浮空气动力学车体';
    } else if (code.startsWith('T')) {
      body = '轻型胶轮捷运车体（APM300）';
    } else {
      body = '$formation 标准轨交车体';
    }

    final driving = isGoA4 ? 'GoA4 全自动无人驾驶（开放车头）' : (maxSpeedKmh >= 120 ? '高速市域信号防护（CTCS/ATO）' : 'CBTC 移动闭塞自动防护（ATO）');

    final String spotting;
    if (isGoA4) {
      spotting = '列车取消传统封闭司机室，站在首尾车厢前端即可透过全景风挡直视隧道区间与信号灯变化。';
    } else if (isThirdRail) {
      spotting = '采用第三轨底部/侧部受流，车顶无传统受电弓，高架段线条显得尤为简洁流畅。';
    } else if (code.startsWith('SMT')) {
      spotting = '进出龙阳路与浦东机场时列车平稳悬浮离轨，高速段窗外建筑急速掠过极具科幻感。';
    } else if (code.startsWith('CRH') || code.startsWith('JC')) {
      spotting = '车内采用市域快线大间距座椅与宽车门兼顾设计，高速运行时隔音与平稳度接近城际动车。';
    } else {
      final year = int.tryParse(introYear.replaceAll(RegExp(r'[^0-9]'), '').padRight(4, '0').substring(0, 4)) ?? 2015;
      spotting = year <= 2008
          ? '属于上海轨交早期经典批次，车头线条与牵引逆变器启动音极具年代辨识度，深受车迷喜爱。'
          : '采用新一代低噪牵引与动态 LCD 电子路线图，车厢照明更柔和且加减速平顺。';
    }
    return (power: power, body: body, driving: driving, spotting: spotting);
  }
}
