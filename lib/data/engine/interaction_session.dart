// Only completed actions are observed. No text, coordinates or train numbers.
enum Interaction {
  home('首页'),
  fare('查票'),
  map('线路'),
  fleet('车辆'),
  origin('选择出发站'),
  destination('选择到达站'),
  compare('比较路线'),
  planner('次卡精算'),
  log('登记此程'),
  save('确认登记'),
  line('查看线路'),
  model('查看车型'),
  swap('交换起止站');

  const Interaction(this.title);
  final String title;
}

enum PickContext { fare, planner, ledger, via }

typedef PickKey = (PickContext, bool, String?);

class InteractionSession {
  final _actions = <Interaction>[];
  final _picks = <(PickKey, String)>[];
  int generation = 0, trials = 0, hits = 0, selections = 0, first = 0, three = 0;
  Interaction? next;

  void clear() {
    generation++;
    trials = hits = selections = first = three = 0;
    _actions.clear();
    _picks.clear();
    next = null;
  }

  String get activity => switch (_actions.lastOrNull) {
    Interaction.line || Interaction.map => '浏览线路',
    Interaction.model || Interaction.fleet => '查看车辆',
    Interaction.save || Interaction.log => '登记行程',
    Interaction.planner => '测算次卡',
    Interaction.origin || Interaction.destination || Interaction.fare || Interaction.compare || Interaction.swap => '查询路线',
    _ => '尚未判断',
  };

  T? _likely<T>(Iterable<T> options) {
    final counts = <T, int>{};
    var total = 0;
    for (final x in options) {
      counts[x] = 1 + (counts[x] ?? 0);
      total++;
    }
    if (total < 3) return null;
    return counts.keys.where((k) => counts[k]! * 4 >= 3 * total).firstOrNull;
  }

  void observe(Interaction action) {
    if (next != null) {
      trials++;
      if (next == action) hits++;
    }
    _actions.add(action);
    if (_actions.length > 64) _actions.removeAt(0);
    next = null;
    for (var length = 3; length >= 1; length--) {
      final options = <Interaction>[];
      for (var end = length; end < _actions.length; end++) {
        var match = true;
        for (var j = 1; j <= length; j++) {
          if (_actions[end - j] != _actions[_actions.length - j]) match = false;
        }
        if (match) options.add(_actions[end]);
      }
      if (options.length >= 3) {
        next = _likely(options);
        break;
      }
    }
  }

  String? suggestion(PickKey key) => _likely(_picks.reversed.where((p) => p.$1 == key).take(6).map((p) => p.$2));

  // Measure the opening shortlist even if the user subsequently searches.
  // Only deliberate, filtered selections teach the short-term query cache.
  void select(PickKey key, String name, List<String> opened, {required bool filtered}) {
    selections++;
    if (opened.firstOrNull == name) first++;
    if (opened.take(3).contains(name)) three++;
    if (!filtered || key.$1 == PickContext.ledger || key.$1 == PickContext.via) return;
    _picks.add((key, name));
    if (_picks.length > 24) _picks.removeAt(0);
  }
}
