import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    engineBridge.pluginRegistry.registrar(forPlugin: "MetroGlass")?.register(MetroGlassFactory(), withId: "metro/glass")
  }
}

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
