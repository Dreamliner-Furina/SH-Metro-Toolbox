// 上海轨道交通 415 站城市业态语义与时空潮汐先验（100% 离线静态表，零额外内存开销）：
// - 专为冷启动（N < 4）与未去过新站探索尾部提供真实城市功能先验：
//   1) 长假前夜 / 返程日：温和抬升两场四站等对外交通枢纽（虹桥火车站、浦东机场、上海火车站、上海南站等）；
//   2) 工作日早高峰（06:30–10:00）：温和抬升核心 CBD 与科创园区（陆家嘴、张江高科、漕河泾、静安寺等）；
//   3) 周末与法定节假日白天（09:30–20:30）：温和抬升热门文旅商圈（迪士尼、南京东路、豫园、新天地、徐家汇、朱家角、滴水湖等）；
//   4) 高校返校/早课窗口：温和照顾松江大学城、同济、复旦、交大、紫竹等高校片区。
// - 严格只作用于冷启动与未见站探索尾分布，绝不干扰已知高频个人通勤目的地的概率排序。

import 'dart:typed_data';

import 'local_destination_ranker.dart' show isHolidayEve, isHolidayReturnDay, shanghaiClock, workingDay;

abstract final class ShanghaiStationSemantics {
  /// 对外交通大枢纽（长假前夜 / 返程日强吸引）
  static const Map<String, double> intercityHubs = {
    '虹桥火车站': 1.0,
    '虹桥2号航站楼': 0.90,
    '虹桥1号航站楼': 0.72,
    '浦东1号2号航站楼': 0.95,
    '上海火车站': 0.92,
    '上海南站': 0.85,
    '上海西站': 0.65,
    '上海松江站': 0.68,
    '龙阳路': 0.60, // 磁浮换乘枢纽
  };

  /// 核心 CBD / 金融与科创办公片区（工作日早高峰强吸引）
  static const Map<String, double> cbdAndTech = {
    '陆家嘴': 1.0,
    '静安寺': 0.95,
    '南京西路': 0.92,
    '人民广场': 0.92,
    '世纪大道': 0.92,
    '张江高科': 0.96,
    '金科路': 0.88,
    '广兰路': 0.80,
    '漕河泾开发区': 0.94,
    '宜山路': 0.84,
    '徐家汇': 0.90,
    '桂林路': 0.76,
    '东方体育中心': 0.82,
    '金沙江路': 0.76,
    '中山公园': 0.80,
    '淞虹路': 0.78,
    '五角场': 0.78,
    '陕西南路': 0.84,
    '一大会址·黄陂南路': 0.84,
    '东昌路': 0.76,
    '商城路': 0.75,
    '汉中路': 0.74,
    '大木桥路': 0.72,
    '龙华中路': 0.70,
    '世博大道': 0.72,
    '国际客运中心': 0.74,
    '提篮桥': 0.74,
    '紫竹高新区': 0.76,
    '西岑': 0.72,
  };

  /// 热门文旅、商圈与休闲目的地（周末 / 节假日 / 傍晚强吸引）
  static const Map<String, double> leisureAndRetail = {
    '迪士尼': 1.0,
    '南京东路': 0.96,
    '豫园': 0.92,
    '人民广场': 0.92,
    '一大会址·新天地': 0.90,
    '新天地': 0.90,
    '一大会址·黄陂南路': 0.86,
    '徐家汇': 0.90,
    '静安寺': 0.88,
    '陆家嘴': 0.92,
    '陕西南路': 0.86,
    '淮海中路': 0.86,
    '中山公园': 0.82,
    '五角场': 0.82,
    '打浦桥': 0.80,
    '常熟路': 0.78,
    '七宝': 0.76,
    '朱家角': 0.82,
    '滴水湖': 0.84,
    '世纪公园': 0.76,
    '上海科技馆': 0.80,
    '中华艺术宫': 0.78,
    '顾村公园': 0.74,
    '龙华': 0.72,
    '环球港': 0.75,
    '金沙江路': 0.78,
    '上海动物园': 0.70,
    '上海野生动物园': 0.76,
  };

  /// 高校科教片区
  static const Map<String, double> universityZones = {
    '松江大学城': 0.95,
    '同济大学': 0.88,
    '复旦大学': 0.88,
    '交通大学': 0.86,
    '东川路': 0.82,
    '上海大学': 0.82,
    '上海财经大学': 0.80,
    '国权路': 0.76,
    '江湾体育场': 0.74,
  };

  /// 对未去过站点或冷启动探索分布施加有界、平滑的时空语义调制，严格保持概率单纯形归一化且不改变已见站相对排序。
  static Float32List modulateExploration({
    required Float32List probs,
    required List<String> stationNames,
    required int originId,
    required int nowMs,
    required Set<String> visitedStations,
    required bool isColdStart,
  }) {
    final dt = shanghaiClock(nowMs);
    final work = workingDay(dt);
    final eve = isHolidayEve(dt);
    final ret = isHolidayReturnDay(dt);
    final minOfDay = dt.hour * 60 + dt.minute;

    final morningCommute = work && minOfDay >= 390 && minOfDay <= 600; // 06:30–10:00
    final leisureWindow = (!work && minOfDay >= 570 && minOfDay <= 1230) || (work && minOfDay >= 1080 && minOfDay <= 1290);
    final campusWindow = (!work && dt.weekday == DateTime.sunday && dt.hour >= 15 && dt.hour <= 21) || morningCommute;

    // 若当前时刻不处于任何显著语义潮汐窗口，零开销直接返回原分布
    if (!eve && !ret && !morningCommute && !leisureWindow && !campusWindow) return probs;

    // 冷启动（N < 4）调制强度略高（上限 +32%），已有历史时仅对未去过站轻度调制（上限 +18%），绝不破坏已学习惯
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
        var boost = 0.0;
        if (eve || ret) {
          final h = intercityHubs[name];
          if (h != null) boost += (eve ? 0.34 : 0.28) * h;
        }
        if (morningCommute) {
          final c = cbdAndTech[name];
          if (c != null) boost += 0.24 * c;
        }
        if (leisureWindow) {
          final l = leisureAndRetail[name];
          if (l != null) boost += (work ? 0.14 : 0.28) * l;
        }
        if (campusWindow) {
          final u = universityZones[name];
          if (u != null) boost += 0.14 * u;
        }
        final mul = 1.0 + (boost * scale).clamp(0.0, isColdStart ? 0.38 : 0.22);
        final v = p * mul;
        out[s] = v;
        unseenOrigMass += p;
        unseenModMass += v;
      }
    }

    // 严格保持「已见站总概率质量」与「未见站总概率质量」守恒，绝不抢占已知常去目的地的 Top-1！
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
    if (!work && minOfDay >= 570 && minOfDay <= 1230) return '周末/假日 · 文旅商圈';
    return null;
  }
}
