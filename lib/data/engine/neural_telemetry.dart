// 真实端侧神经引擎遥测、事件流与预测快照模型。
// 所有字段均来自真实推理与训练过程；无数据时返回空集合或 null，严禁伪造随机指标。

import 'dart:convert';
import 'dart:typed_data';

import 'amie_fast_path.dart';

enum EngineLifecycleState {
  offline('OFFLINE', '个性化已关闭'),
  rulesOnly('RULES', '仅规则模式'),
  paused('PAUSED', '学习已暂停'),
  loading('LOADING', '加载基座权重'),
  idle('IDLE', '基座就绪 · 待命'),
  inferring('INFER', '实时推理中'),
  training('ADAPT', '端侧增量适应中'),
  adapting('ADAPT', '少样本适应中'),
  active('ACTIVE', 'AMIE 混合引擎接管'),
  shadow('SHADOW', '影子评估中'),
  fallback('FALLBACK', '异常回退规则');

  const EngineLifecycleState(this.code, this.label);
  final String code;
  final String label;
}

enum NeuralEventKind {
  load('LOAD', '模型加载'),
  infer('INFER', '实时推理'),
  train('TRAIN', '端侧训练'),
  adapt('ADAPT', '无梯度适应'),
  eval('EVAL', '回放评估'),
  drift('DRIFT', '行为漂移'),
  fallback('FALLBACK', '安全回退'),
  control('CTRL', '控制操作');

  const NeuralEventKind(this.tag, this.label);
  final String tag;
  final String label;
}

class NeuralEvent {
  const NeuralEvent({required this.timestampMs, required this.kind, required this.title, required this.detail});

  final int timestampMs;
  final NeuralEventKind kind;
  final String title;
  final String detail;

  Map<String, Object?> toJson() => {'timestampMs': timestampMs, 'kind': kind.tag, 'title': title, 'detail': detail};
}

class LearningCurvePoint {
  const LearningCurvePoint({
    required this.step,
    required this.loss,
    required this.gradNorm,
    required this.v3Hit,
    required this.ruleHit,
    required this.copyGate,
    required this.isDrift,
    required this.latencyMicros,
  });

  final int step;
  final double loss;
  final double gradNorm;
  final bool v3Hit;
  final bool ruleHit;
  final double copyGate;
  final bool isDrift;
  final int latencyMicros;

  Map<String, Object?> toJson() => {
    'step': step,
    'loss': double.parse(loss.toStringAsFixed(4)),
    'gradNorm': double.parse(gradNorm.toStringAsFixed(4)),
    'v3Hit': v3Hit,
    'ruleHit': ruleHit,
    'copyGate': double.parse(copyGate.toStringAsFixed(4)),
    'isDrift': isDrift,
    'latencyMicros': latencyMicros,
  };
}

class CandidateBreakdown {
  const CandidateBreakdown({
    required this.stationName,
    required this.finalScore,
    required this.pFinal,
    required this.pGlobal,
    required this.pPtr,
    required this.statMass,
    required this.ruleScore,
    required this.isUnseen,
    required this.reason,
    this.pPrior = 0.0,
    this.pBayes = 0.0,
    this.pEpisodic = 0.0,
  });

  final String stationName;
  final double finalScore;
  final double pFinal;
  final double pGlobal; // Explore / Global 415-station probability
  final double pPtr; // Repeat / Episodic pointer probability
  final double statMass;
  final double ruleScore;
  final bool isUnseen;
  final String reason;
  final double pPrior;
  final double pBayes;
  final double pEpisodic;

  Map<String, Object?> toJson() => {
    'station': stationName,
    'finalScore': double.parse(finalScore.toStringAsFixed(4)),
    'pFinal': double.parse(pFinal.toStringAsFixed(5)),
    'pExplore': double.parse(pGlobal.toStringAsFixed(5)),
    'pRepeat': double.parse(pPtr.toStringAsFixed(5)),
    'pPrior': double.parse(pPrior.toStringAsFixed(5)),
    'pBayes': double.parse(pBayes.toStringAsFixed(5)),
    'pEpisodic': double.parse(pEpisodic.toStringAsFixed(5)),
    'statMass': double.parse(statMass.toStringAsFixed(5)),
    'ruleScore': double.parse(ruleScore.toStringAsFixed(4)),
    'isUnseen': isUnseen,
    'reason': reason,
  };
}

/// Bounded in-memory samples only. The diagnostic JSON never includes tensors.
class AmieTrace {
  const AmieTrace(
    this.raw,
    this.probabilities,
    this.fast,
    this.bayes,
    this.episodic,
    this.prior,
    this.neural,
    this.explore,
    this.repeat,
    this.z,
    this.states,
    this.phase,
    this.cooldown,
    this.contextMicros, [
    this.transit = const [],
    this.components = const [],
  ]);
  final Float32List raw, probabilities, fast, bayes, episodic, prior;
  final Float32List? neural, explore, repeat, z;
  final List<Float32List> states;
  final List<double> phase, transit;
  final List<Float32List> components;
  final int cooldown, contextMicros;
}

class PredictionObservation {
  final AmieTrace? trace;
  const PredictionObservation({
    required this.timestampMs,
    required this.originName,
    required this.isOriginTask,
    required this.sourceLabel,
    required this.fallbackReason,
    required this.copyGate,
    required this.latencyMicros,
    required this.historyCount,
    required this.candidates,
    required this.attentions,
    required this.memoryLabels,
    required this.memoryAgesDays,
    required this.visitedStations,
    this.computePath = AmieComputePath.neuralDeep,
    this.routingReason = '',
    this.fastPathMicros = 0,
    this.neuralPathMicros = 0,
    this.posteriorEntropy = 0.0,
    this.bayesWeight = 0.3,
    this.neuralWeight = 0.7,
    this.zUserNorm = 0.0,
    this.zUserHead8 = const [],
    this.topEpisodes = const [],
    this.utilityDecision,
    this.trace,
  });

  final int timestampMs;
  final String? originName;
  final bool isOriginTask;
  final String sourceLabel;
  final String? fallbackReason;
  final double copyGate; // Repeat probability gate r in [0, 1]
  final int latencyMicros;
  final int historyCount;
  final List<CandidateBreakdown> candidates;

  /// Real attention weights [loop][head][memIdx] from Single-Query Cross-Attention.
  final List<List<Float32List>> attentions;
  final List<String> memoryLabels;
  final List<double> memoryAgesDays;
  final Set<String> visitedStations;

  // AMIE Hybrid Intelligence Observatory fields (100% real runtime state)
  final AmieComputePath computePath;
  final String routingReason;
  final int fastPathMicros;
  final int neuralPathMicros;
  final double posteriorEntropy;
  final double bayesWeight;
  final double neuralWeight;
  final double zUserNorm;
  final List<double> zUserHead8;
  final List<EpisodicHit> topEpisodes;
  final AmieUtilityDecision? utilityDecision;

  Map<String, Object?> toJson() => {
    'timestampMs': timestampMs,
    'origin': originName,
    'task': isOriginTask ? 'origin' : 'destination',
    'computePath': computePath.code,
    'routingReason': routingReason,
    'source': sourceLabel,
    'fallbackReason': fallbackReason,
    'repeatGate': double.parse(copyGate.toStringAsFixed(4)),
    'latencyMicros': latencyMicros,
    'fastPathMicros': fastPathMicros,
    'neuralPathMicros': neuralPathMicros,
    'posteriorEntropy': double.parse(posteriorEntropy.toStringAsFixed(4)),
    'expertWeights': {
      'bayesEpisodic': double.parse(bayesWeight.toStringAsFixed(4)),
      'amieNeural': double.parse(neuralWeight.toStringAsFixed(4)),
    },
    'zUserNorm': double.parse(zUserNorm.toStringAsFixed(4)),
    'zUserHead8': [for (final v in zUserHead8) double.parse(v.toStringAsFixed(4))],
    'utilityDecision': utilityDecision?.toJson(),
    'topEpisodes': [for (final e in topEpisodes) e.toJson()],
    'historyCount': historyCount,
    'candidates': [for (final c in candidates) c.toJson()],
    'memoryTokens': memoryLabels.length,
    'attentionLoops': attentions.length,
  };
}

class LayerParamSpec {
  const LayerParamSpec({required this.name, required this.shapeLabel, required this.params, required this.trainable, required this.l2Norm});

  final String name;
  final String shapeLabel;
  final int params;
  final bool trainable;
  final double l2Norm;

  Map<String, Object?> toJson() => {
    'name': name,
    'shape': shapeLabel,
    'params': params,
    'trainable': trainable,
    'l2Norm': double.parse(l2Norm.toStringAsFixed(4)),
  };
}

class NeuralTelemetryBus {
  static const int maxEvents = 64;
  static const int maxLatencySamples = 40;

  final List<NeuralEvent> _events = [];
  final List<int> _inferenceMicros = [];
  PredictionObservation? lastObservation;
  bool collecting = false;
  final _frames = <PredictionObservation>[];
  List<PredictionObservation> get frames => List.unmodifiable(_frames);

  void stopCapture() {
    collecting = false;
    _frames.clear();
    if (lastObservation?.trace != null) lastObservation = null;
  }

  int lastTrainMicros = 0;
  int totalInferences = 0;

  List<NeuralEvent> get events => List.unmodifiable(_events);
  List<int> get inferenceMicros => List.unmodifiable(_inferenceMicros);
  int? get lastInferenceMicros => _inferenceMicros.isEmpty ? null : _inferenceMicros.last;
  double? get avgInferenceMicros => _inferenceMicros.isEmpty ? null : _inferenceMicros.reduce((a, b) => a + b) / _inferenceMicros.length;

  void log(NeuralEventKind kind, String title, String detail, {int? timestampMs}) {
    _events.insert(
      0,
      NeuralEvent(timestampMs: timestampMs ?? DateTime.now().millisecondsSinceEpoch, kind: kind, title: title, detail: detail),
    );
    if (_events.length > maxEvents) _events.removeLast();
  }

  void recordInference(PredictionObservation obs) {
    if (!collecting) return;
    lastObservation = obs;
    if (collecting) {
      _frames.insert(0, obs);
      if (_frames.length > 12) _frames.removeLast();
    }
    totalInferences++;
    _inferenceMicros.add(obs.latencyMicros);
    if (_inferenceMicros.length > maxLatencySamples) _inferenceMicros.removeAt(0);
    final top = obs.candidates.isEmpty ? '无候选' : obs.candidates.first.stationName;
    log(
      obs.fallbackReason != null ? NeuralEventKind.fallback : NeuralEventKind.infer,
      obs.isOriginTask ? '出发站推理 → $top' : '${obs.originName ?? ''} → $top',
      '来源=${obs.sourceLabel} · 门控=${(obs.copyGate * 100).toStringAsFixed(0)}% · ${obs.latencyMicros}µs'
      '${obs.fallbackReason != null ? ' · 回退: ${obs.fallbackReason}' : ''}',
      timestampMs: obs.timestampMs,
    );
  }

  void clear() {
    _events.clear();
    _frames.clear();
    _inferenceMicros.clear();
    lastObservation = null;
    lastTrainMicros = 0;
    totalInferences = 0;
  }

  String encodeDiagnosticsJson({
    required EngineLifecycleState state,
    required Map<String, Object?> modelInfo,
    required List<LearningCurvePoint> curve,
    required List<LayerParamSpec> layers,
  }) {
    final payload = {
      'exportedAt': DateTime.now().toIso8601String(),
      'engineState': state.code,
      'modelInfo': modelInfo,
      'runtime': {
        'totalInferences': totalInferences,
        'lastInferenceMicros': lastInferenceMicros,
        'avgInferenceMicros': avgInferenceMicros == null ? null : double.parse(avgInferenceMicros!.toStringAsFixed(1)),
        'lastTrainMicros': lastTrainMicros,
        'inferenceHistoryMicros': _inferenceMicros,
      },
      'layers': [for (final l in layers) l.toJson()],
      'learningCurve': [for (final pt in curve) pt.toJson()],
      'lastPrediction': lastObservation?.toJson(),
      'recentEvents': [for (final e in _events.take(30)) e.toJson()],
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }
}
