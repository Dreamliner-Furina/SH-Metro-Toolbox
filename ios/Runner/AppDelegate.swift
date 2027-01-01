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
        case "setNativeEnabled":
          if let args = call.arguments as? [String: Any], let enabled = args["enabled"] as? Bool {
            AutoCaptureFileStore.shared.setEnabled(enabled)
          }
          result(nil)
        case "drainCapturedQueue":
          result(AutoCaptureFileStore.shared.drainQueue())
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

/// 线程安全的极简本地队列，供 iOS 快捷指令 AppIntent、shmetro:// 深链与 Flutter 主界面共享，零后台常驻功耗。
final class AutoCaptureFileStore: @unchecked Sendable {
  static let shared = AutoCaptureFileStore()
  private let lock = NSLock()
  private let maxQueue = 120
  private let maxDiag = 16

  private func dirURL() -> URL? {
    guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
      return nil
    }
    let dir = base.appendingPathComponent("ShanghaiMetroFare", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
  }

  func setEnabled(_ enabled: Bool) {
    lock.lock()
    defer { lock.unlock() }
    guard let url = dirURL()?.appendingPathComponent("auto_record_enabled.flag") else { return }
    try? (enabled ? "1" : "0").write(to: url, atomically: true, encoding: .utf8)
  }

  func append(pkg: String, text: String, timestampMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) {
    let clean = text
      .components(separatedBy: .whitespacesAndNewlines)
      .filter { !$0.isEmpty }
      .joined(separator: " ")
      .prefix(480)
    guard !clean.isEmpty else { return }

    let payload: [String: Any] = ["ts": timestampMs, "pkg": pkg, "text": String(clean)]
    guard let data = try? JSONSerialization.data(withJSONObject: payload),
          let line = String(data: data, encoding: .utf8) else {
      return
    }

    lock.lock()
    defer { lock.unlock() }
    guard let dir = dirURL() else { return }
    appendLine(line, to: dir.appendingPathComponent("auto_capture_queue.jsonl"), maxLines: maxQueue)
    appendLine(line, to: dir.appendingPathComponent("auto_capture_diag.jsonl"), maxLines: maxDiag)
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
    if !parts.isEmpty {
      append(pkg: "ios.shortcut.url", text: parts.joined(separator: " · "))
    }
  }

  func drainQueue() -> [[String: Any]] {
    lock.lock()
    defer { lock.unlock() }
    guard let file = dirURL()?.appendingPathComponent("auto_capture_queue.jsonl"),
          FileManager.default.fileExists(atPath: file.path) else {
      return []
    }
    let items = readMaps(from: file)
    try? "".write(to: file, atomically: true, encoding: .utf8)
    return items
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
    if lines.count > maxLines {
      lines = Array(lines.suffix(maxLines))
    }
    try? (lines.joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
  }

  private func readMaps(from file: URL) -> [[String: Any]] {
    guard let raw = try? String(contentsOf: file, encoding: .utf8) else { return [] }
    var out: [[String: Any]] = []
    for line in raw.split(whereSeparator: \.isNewline) {
      guard let data = line.data(using: .utf8),
            let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        continue
      }
      out.append(obj)
    }
    return out
  }
}

#if canImport(AppIntents)
/// iOS 快捷指令「交易」自动化原生动作：刷 Apple Pay 上海交通卡后后台静默写入本地队列，不拉起界面、零后台常驻。
@available(iOS 16.0, *)
struct LogMetroTransitIntent: AppIntent {
  static var title: LocalizedStringResource = "记录上海轨交/公交行程"
  static var description = IntentDescription("配合快捷指令「交易」自动化，在刷 Apple Pay 上海交通卡时静默记录乘车与扣款。")
  static var openAppWhenRun: Bool = false

  @Parameter(title: "交易/通知原文")
  var text: String?

  @Parameter(title: "出发站（可选）")
  var origin: String?

  @Parameter(title: "到达站（可选）")
  var dest: String?

  @Parameter(title: "扣款金额（元，可选）")
  var amount: Double?

  @Parameter(title: "这是公交刷卡", default: false)
  var isBus: Bool

  func perform() async throws -> some IntentResult {
    var parts: [String] = []
    if isBus { parts.append("公交车") }
    if let o = origin?.trimmingCharacters(in: .whitespacesAndNewlines), !o.isEmpty {
      parts.append("进站：\(o)")
    }
    if let d = dest?.trimmingCharacters(in: .whitespacesAndNewlines), !d.isEmpty {
      parts.append("出站：\(d)")
    }
    if let t = text?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty {
      parts.append(t)
    }
    if let a = amount, a > 0 {
      parts.append(String(format: "扣款 ¥%.2f", a))
    }
    if parts.isEmpty {
      parts.append("上海地铁 行程进行中")
    }
    AutoCaptureFileStore.shared.append(pkg: "ios.appintent", text: parts.joined(separator: " · "))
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
        "记录上海地铁行程到\(.applicationName)"
      ],
      shortTitle: "记录轨交行程",
      systemImageName: "tram.fill"
    )
  }
}
#endif

/// UIKit composites the glass over Flutter's Metal surface. Flutter retains
/// hit testing, accessibility and the same glyphs on both platforms.
private final class MetroGlassFactory: NSObject, FlutterPlatformViewFactory {
  func create(withFrame frame: CGRect, viewIdentifier viewId: Int64,
              arguments args: Any?) -> FlutterPlatformView {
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
