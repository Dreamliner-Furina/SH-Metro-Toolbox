// Variable-order transition counts, bounded to the current foreground session.
// Predicts only which root tab may be needed, never changes navigation itself.
class SessionNavigation {
  final _tabs = <int>[];
  int trials = 0, hits = 0;
  int? _next;
  void clear() {
    _tabs.clear();
    _next = null;
    trials = hits = 0;
  }

  int? visit(int previous, int current) {
    if (_next != null) {
      trials++;
      if (_next == current) hits++;
    }
    if (_tabs.isEmpty || _tabs.last != previous) _tabs.add(previous);
    _tabs.add(current);
    if (_tabs.length > 48) _tabs.removeRange(0, _tabs.length - 48);
    _next = null;
    for (final order in [2, 1]) {
      final counts = <int, int>{};
      var total = 0;
      for (var i = order - 1; i < _tabs.length - 1; i++) {
        if (_tabs[i] != current || (order == 2 && _tabs[i - 1] != previous)) continue;
        counts.update(_tabs[i + 1], (x) => x + 1, ifAbsent: () => 1);
        total++;
      }
      if (total < 3) continue;
      for (final e in counts.entries) {
        if (e.value * 4 >= 3 * total) _next = e.key;
      }
      break;
    }
    return _next;
  }
}
