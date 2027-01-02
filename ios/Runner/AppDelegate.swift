import CoreLocation
import Flutter
import UIKit
#if canImport(AppIntents)
import AppIntents
#endif

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var autoRecordChannel: FlutterMethodChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // 若由系统 Significant Location Change 在后台唤醒，确保原生定位委托已就绪
    IOSLowDrainLocationManager.shared.restorePassiveIfEnabled()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    engineBridge.pluginRegistry.registrar(forPlugin: "MetroGlass")?.register(MetroGlassFactory(), withId: "metro/glass")

    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "AutoRecord") {
      let channel = FlutterMethodChannel(name: "com.shmetro.toolbox/auto_record", binaryMessenger: registrar.messenger())
      channel.setMethodCallHandler { call, result in
        switch call.method {
        case "isNotificationAccessGranted":
          result(false)
        case "openAppBatterySettings":
          if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
          }
          result(nil)
        case "setNativeConfig":
          if let args = call.arguments as? [String: Any] {
            let enabled = args["enabled"] as? Bool ?? false
            let locationAssist = args["locationAssist"] as? Bool ?? true
            let passiveLocation = args["passiveLocation"] as? Bool ?? false
            AutoCaptureFileStore.shared.writeConfig(enabled: enabled, locationAssist: locationAssist, passiveLocation: passiveLocation)
            IOSLowDrainLocationManager.shared.syncPassive(enabled: enabled && passiveLocation)
          }
          result(nil)
        case "getLocationStatus":
          result(IOSLowDrainLocationManager.shared.statusMap())
        case "requestForegroundLocation":
          IOSLowDrainLocationManager.shared.requestForeground { granted in
            result(granted)
          }
        case "getCurrentLocation":
          IOSLowDrainLocationManager.shared.fetchQuickFix { loc in
            if let loc = loc {
              result(["lat": loc.coordinate.latitude, "lon": loc.coordinate.longitude, "acc": loc.horizontalAccuracy])
            } else {
              result(nil)
            }
          }
        case "readCaptureBatch":
          result(AutoCaptureFileStore.shared.readBatch())
        case "ackCaptureBatch":
          result(AutoCaptureFileStore.shared.acknowledgeBatch(call.arguments as? String ?? ""))
        case "readDiagnosticLog":
          result(AutoCaptureFileStore.shared.readDiag())
        case "clearDiagnosticLog":
          AutoCaptureFileStore.shared.clearDiag()
          result(nil)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
      autoRecordChannel = channel
    }
  }
}

/// iOS 极低功耗定位管理器：单次定位用 requestLocation（kCLLocationAccuracyHundredMeters），后台可选 Significant Location Changes。
final class IOSLowDrainLocationManager: NSObject, CLLocationManagerDelegate {
  static let shared = IOSLowDrainLocationManager()
  private let manager = CLLocationManager()
  private var authCompletions: [(Bool) -> Void] = []
  private var fixCompletions: [(CLLocation?) -> Void] = []
  private var passiveActive = false

  override init() {
    super.init()
    manager.delegate = self
    manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
  }

  func statusMap() -> [String: Bool] {
    let st = manager.authorizationStatus
    let fg = (st == .authorizedWhenInUse || st == .authorizedAlways)
    let bg = (st == .authorizedAlways)
    return ["foreground": fg, "background": bg]
  }

  func requestForeground(_ completion: @escaping (Bool) -> Void) {
    let st = manager.authorizationStatus
    if st == .authorizedWhenInUse || st == .authorizedAlways {
      completion(true)
      return
    }
    if st == .denied || st == .restricted {
      completion(false)
      return
    }
    authCompletions.append(completion)
    manager.requestWhenInUseAuthorization()
  }

  func bestCachedLocation(maxAgeSec: TimeInterval = 180) -> CLLocation? {
    guard let loc = manager.location else { return nil }
    if abs(loc.timestamp.timeIntervalSinceNow) <= maxAgeSec, loc.horizontalAccuracy > 0, loc.horizontalAccuracy <= 600 {
      return loc
    }
    return nil
  }

  func fetchQuickFix(_ completion: @escaping (CLLocation?) -> Void) {
    let st = manager.authorizationStatus
    guard st == .authorizedWhenInUse || st == .authorizedAlways else {
      completion(nil)
      return
    }
    if let cached = bestCachedLocation(maxAgeSec: 120) {
      completion(cached)
      return
    }
    fixCompletions.append(completion)
    manager.requestLocation()
    DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) { [weak self] in
      guard let self = self, !self.fixCompletions.isEmpty else { return }
      let cbs = self.fixCompletions
      self.fixCompletions.removeAll()
      let fallback = self.bestCachedLocation(maxAgeSec: 600)
      cbs.forEach { $0(fallback) }
    }
  }

  func restorePassiveIfEnabled() {
    let cfg = AutoCaptureFileStore.shared.readConfig()
    syncPassive(enabled: cfg.enabled && cfg.passiveLocation)
  }

  func syncPassive(enabled: Bool) {
    let canBg = manager.authorizationStatus == .authorizedAlways
    if enabled && canBg {
      if !passiveActive {
        manager.startMonitoringSignificantLocationChanges()
        passiveActive = true
      }
    } else if passiveActive {
      manager.stopMonitoringSignificantLocationChanges()
      passiveActive = false
    }
  }

  func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    let st = manager.authorizationStatus
    let fg = (st == .authorizedWhenInUse || st == .authorizedAlways)
    if !authCompletions.isEmpty {
      let cbs = authCompletions
      authCompletions.removeAll()
      cbs.forEach { $0(fg) }
    }
    restorePassiveIfEnabled()
  }

  func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
    guard let latest = locations.last else { return }
    if !fixCompletions.isEmpty {
      let cbs = fixCompletions
      fixCompletions.removeAll()
      cbs.forEach { $0(latest) }
    }
    if passiveActive && latest.horizontalAccuracy > 0 && latest.horizontalAccuracy <= 550 {
      AutoCaptureFileStore.shared.append(
        pkg: "ios.significant.loc",
        text: "",
        lat: latest.coordinate.latitude,
        lon: latest.coordinate.longitude,
        acc: latest.horizontalAccuracy,
        kind: "loc",
        addToDiag: false
      )
    }
  }

  func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
    if !fixCompletions.isEmpty {
      let cbs = fixCompletions
      fixCompletions.removeAll()
      let fallback = bestCachedLocation(maxAgeSec: 600)
      cbs.forEach { $0(fallback) }
    }
  }
}

/// 线程安全的极简本地队列，供 iOS 快捷指令 AppIntent、shmetro:// 深链、显著位置变化与 Flutter 主界面共享。
final class AutoCaptureFileStore: @unchecked Sendable {
  static let shared = AutoCaptureFileStore()
  private let lock = NSLock()
  private let maxQueue = 160
  private let maxDiag = 20

  struct NativeConfig {
    let enabled: Bool
    let locationAssist: Bool
    let passiveLocation: Bool
  }

  private func dirURL() -> URL? {
    guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
      return nil
    }
    let dir = base.appendingPathComponent("ShanghaiMetroFare", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
  }

  func writeConfig(enabled: Bool, locationAssist: Bool, passiveLocation: Bool) {
    lock.lock()
    defer { lock.unlock() }
    guard let url = dirURL()?.appendingPathComponent("auto_record_config.json"),
          let data = try? JSONSerialization.data(withJSONObject: [
            "enabled": enabled,
            "locationAssist": locationAssist,
            "passiveLocation": passiveLocation,
          ]) else { return }
    try? data.write(to: url, options: .atomic)
  }

  func readConfig() -> NativeConfig {
    lock.lock()
    defer { lock.unlock() }
    guard let url = dirURL()?.appendingPathComponent("auto_record_config.json"),
          let data = try? Data(contentsOf: url),
          let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
      return NativeConfig(enabled: false, locationAssist: true, passiveLocation: false)
    }
    return NativeConfig(
      enabled: j["enabled"] as? Bool ?? false,
      locationAssist: j["locationAssist"] as? Bool ?? true,
      passiveLocation: j["passiveLocation"] as? Bool ?? false
    )
  }

  func append(
    pkg: String,
    text: String,
    timestampMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
    lat: Double? = nil,
    lon: Double? = nil,
    acc: Double? = nil,
    kind: String = "notif",
    addToDiag: Bool = true
  ) {
    let config = readConfig()
    guard config.enabled, kind != "loc" || config.passiveLocation else { return }
    let clean = text
      .components(separatedBy: .whitespacesAndNewlines)
      .filter { !$0.isEmpty }
      .joined(separator: " ")
      .prefix(480)
    if clean.isEmpty && kind != "loc" { return }

    var payload: [String: Any] = ["ts": timestampMs, "pkg": pkg, "text": String(clean), "kind": kind]
    if (kind == "loc" || config.locationAssist), let lat = lat, let lon = lon, abs(lat) <= 90, abs(lon) <= 180 {
      payload["lat"] = lat
      payload["lon"] = lon
      if let acc = acc { payload["acc"] = acc }
    }
    guard let data = try? JSONSerialization.data(withJSONObject: payload),
          let line = String(data: data, encoding: .utf8) else {
      return
    }

    lock.lock()
    defer { lock.unlock() }
    guard let dir = dirURL() else { return }
    appendLine(line, to: dir.appendingPathComponent("auto_capture_queue.jsonl"), maxLines: maxQueue)
    if addToDiag {
      appendLine(line, to: dir.appendingPathComponent("auto_capture_diag.jsonl"), maxLines: maxDiag)
    }
  }

  func handleDeepLink(_ url: URL) {
    guard url.scheme == "shmetro", url.host == "auto-log" else { return }
    guard let comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return }
    let items = comps.queryItems ?? []
    func param(_ name: String) -> String? {
      items.first(where: { $0.name == name })?.value?.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    var parts: [String] = []
    if let o = param("origin"), !o.isEmpty { parts.append("进站：\(o)") }
    if let d = param("dest"), !d.isEmpty { parts.append("出站：\(d)") }
    if let t = param("text"), !t.isEmpty { parts.append(t) }
    if let a = param("amount"), !a.isEmpty { parts.append("扣款 ¥\(a)") }
    let lat = param("lat").flatMap(Double.init)
    let lon = param("lon").flatMap(Double.init)
    if !parts.isEmpty {
      if parts.count == 1 && param("amount") != nil { parts.insert("地铁", at: 0) }
      append(pkg: "ios.shortcut.url", text: parts.joined(separator: " · "), lat: lat, lon: lon)
    }
  }

  func readBatch() -> [String: Any]? {
    lock.lock()
    defer { lock.unlock() }
    guard let dir = dirURL() else { return nil }
    let manager = FileManager.default
    do {
      let files = try manager.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
      let batch: URL
      if let existing = files.first(where: { $0.lastPathComponent.hasPrefix("pending_capture_") && $0.pathExtension == "jsonl" }) {
        batch = existing
      } else {
        let queue = dir.appendingPathComponent("auto_capture_queue.jsonl")
        guard manager.fileExists(atPath: queue.path) else { return nil }
        batch = dir.appendingPathComponent("pending_capture_\(UUID().uuidString).jsonl")
        try manager.moveItem(at: queue, to: batch)
      }
      guard manager.isReadableFile(atPath: batch.path) else { return nil }
      return ["id": batch.lastPathComponent, "events": readMaps(from: batch)]
    } catch {
      return nil
    }
  }

  func acknowledgeBatch(_ id: String) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    guard let dir = dirURL(), id.hasPrefix("pending_capture_"), id.hasSuffix(".jsonl"),
          !id.contains("/") else { return false }
    do {
      try FileManager.default.removeItem(at: dir.appendingPathComponent(id))
      return true
    } catch {
      return false
    }
  }

  func readDiag() -> [[String: Any]] {
    lock.lock()
    defer { lock.unlock() }
    guard let file = dirURL()?.appendingPathComponent("auto_capture_diag.jsonl"),
          FileManager.default.fileExists(atPath: file.path) else {
      return []
    }
    return readMaps(from: file).reversed()
  }

  func clearDiag() {
    lock.lock()
    defer { lock.unlock() }
    guard let file = dirURL()?.appendingPathComponent("auto_capture_diag.jsonl") else { return }
    try? "".write(to: file, atomically: true, encoding: .utf8)
  }

  private func appendLine(_ line: String, to file: URL, maxLines: Int) {
    var lines: [String] = []
    if let existing = try? String(contentsOf: file, encoding: .utf8) {
      lines = existing.split(whereSeparator: \.isNewline).map(String.init).filter { !$0.isEmpty }
    }
    lines.append(line)
    if lines.count > maxLines { lines = Array(lines.suffix(maxLines)) }
    try? (lines.joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
  }

  private func readMaps(from file: URL) -> [[String: Any]] {
    guard let raw = try? String(contentsOf: file, encoding: .utf8) else { return [] }
    var out: [[String: Any]] = []
    for line in raw.split(whereSeparator: \.isNewline) {
      guard let data = line.data(using: .utf8),
            let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
      out.append(obj)
    }
    return out
  }
}

#if canImport(AppIntents)
/// iOS 快捷指令「交易」自动化原生动作：刷 Apple Pay 交通卡后静默写入本地队列（支持附带经纬度补站），不拉起界面、零后台常驻。
@available(iOS 16.0, *)
struct LogMetroTransitIntent: AppIntent {
  static var title: LocalizedStringResource = "记录轨交/公交行程"
  static var description = IntentDescription("配合快捷指令「交易」自动化，在刷 Apple Pay 交通卡时静默记录乘车与扣款（支持全国 26 城）。")
  static var openAppWhenRun: Bool = false

  @Parameter(title: "交易/通知原文")
  var text: String?

  @Parameter(title: "出发站（可选）")
  var origin: String?

  @Parameter(title: "到达站（可选）")
  var dest: String?

  @Parameter(title: "扣款金额（元，可选）")
  var amount: Double?

  @Parameter(title: "纬度（可选，用于匹配最近车站）")
  var latitude: Double?

  @Parameter(title: "经度（可选，用于匹配最近车站）")
  var longitude: Double?

  @Parameter(title: "这是公交刷卡", default: false)
  var isBus: Bool

  func perform() async throws -> some IntentResult {
    var parts: [String] = []
    if isBus { parts.append("公交车") }
    if let o = origin?.trimmingCharacters(in: .whitespacesAndNewlines), !o.isEmpty { parts.append("进站：\(o)") }
    if let d = dest?.trimmingCharacters(in: .whitespacesAndNewlines), !d.isEmpty { parts.append("出站：\(d)") }
    if let t = text?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty { parts.append(t) }
    if let a = amount, a > 0 { parts.append(String(format: "扣款 ¥%.2f", a)) }
    // A transaction with amount only must reach the pending queue. A blank
    // automation must never create a fictitious entry or consume a real one.
    guard !parts.isEmpty, !(isBus && parts.count == 1) else { return .result() }
    if !isBus { parts.insert("地铁", at: 0) }
    AutoCaptureFileStore.shared.append(
      pkg: "ios.appintent",
      text: parts.joined(separator: " · "),
      lat: latitude,
      lon: longitude
    )
    return .result()
  }
}

@available(iOS 16.0, *)
struct MetroToolboxShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: LogMetroTransitIntent(),
      phrases: [
        "用\(.applicationName)记录地铁行程",
        "记录轨交行程到\(.applicationName)"
      ],
      shortTitle: "记录轨交行程",
      systemImageName: "tram.fill"
    )
  }
}
#endif

private final class MetroGlassFactory: NSObject, FlutterPlatformViewFactory {
  func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) -> FlutterPlatformView {
    MetroGlassView(frame: frame)
  }
}

private final class MetroGlassView: NSObject, FlutterPlatformView {
  private let surface: UIVisualEffectView

  init(frame: CGRect) {
    let effect: UIVisualEffect
    #if compiler(>=6.2)
    if #available(iOS 26.0, *) {
      effect = UIGlassEffect(style: .regular)
    } else {
      effect = UIBlurEffect(style: .systemChromeMaterial)
    }
    #else
    effect = UIBlurEffect(style: .systemChromeMaterial)
    #endif
    surface = UIVisualEffectView(effect: effect)
    super.init()
    surface.frame = frame
    surface.isUserInteractionEnabled = false
    surface.layer.cornerCurve = .continuous
    surface.layer.cornerRadius = 22
    surface.clipsToBounds = true
  }

  func view() -> UIView { surface }
}
