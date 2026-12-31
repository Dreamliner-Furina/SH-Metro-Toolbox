import CoreText
import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: - Relay Dispatch Panel Typography (SIL OFL D-DIN Latin/Digits + Panel12RelayIndustrialR8 Chinese)

@MainActor
enum RelayPanelTypography {
    static let relayChinesePS = "Panel12RelayIndustrialR8-Regular"
    static let dinRegularPS = "D-DIN"
    static let dinBoldPS = "D-DIN-Bold"

    private struct FontCacheKey: Hashable {
        let sizeTenths: Int
        let boldLatin: Bool
    }

    private static var didRegister = false

    static func registerBundledFontsIfNeeded(in bundle: Bundle = .main) {
        guard !didRegister else { return }
        didRegister = true
        for name in ["Panel12RelayIndustrialR8-Regular", "D-DIN", "D-DIN-Bold"] {
            let url = bundle.url(forResource: name, withExtension: "ttf")
                ?? bundle.url(forResource: name, withExtension: "ttf", subdirectory: "Fonts")
            if let url {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
    }

    private static func usesBoldLatin(weight: Font.Weight, size: CGFloat) -> Bool {
        switch weight {
        case .bold, .heavy, .black:
            return size >= 13.5
        default:
            return false
        }
    }

    #if canImport(UIKit)
    private static var uiFontCache: [FontCacheKey: UIFont] = [:]

    /// Composite UIFont pairing open-source German DIN 1451 (`D-DIN` / `D-DIN-Bold`) for engraved
    /// relay-panel Latin codes & numerals (`N12-1204G`, `11Z1`, `11A01`, `¥210.0`) cascading directly
    /// to `Panel12RelayIndustrialR8-Regular` (控制盘体二代工业修订八版) for all CJK characters & arrows.
    static func compositeUIFont(size: CGFloat, weight: Font.Weight = .regular) -> UIFont {
        let boldLatin = usesBoldLatin(weight: weight, size: size)
        let key = FontCacheKey(
            sizeTenths: Int((size * 10).rounded()),
            boldLatin: boldLatin
        )
        if let cached = uiFontCache[key] {
            return cached
        }

        registerBundledFontsIfNeeded()

        let latinPS = boldLatin ? dinBoldPS : dinRegularPS
        let chineseDesc = UIFontDescriptor(fontAttributes: [
            .name: relayChinesePS,
            .size: size
        ])
        let baseDesc = UIFontDescriptor(fontAttributes: [
            .name: latinPS,
            .size: size,
            UIFontDescriptor.AttributeName(rawValue: kCTFontCascadeListAttribute as String): [chineseDesc]
        ])
        let built = UIFont(descriptor: baseDesc, size: size)
        uiFontCache[key] = built
        return built
    }

    static func compositeFont(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        Font(compositeUIFont(size: size, weight: weight))
    }

    static func compositeFont(_ textStyle: Font.TextStyle, weight: Font.Weight = .regular) -> Font {
        let pointSize = UIFont.preferredFont(forTextStyle: uiTextStyle(from: textStyle)).pointSize
        return Font(compositeUIFont(size: pointSize, weight: weight))
    }

    private static func uiTextStyle(from style: Font.TextStyle) -> UIFont.TextStyle {
        switch style {
        case .largeTitle: .largeTitle
        case .title: .title1
        case .title2: .title2
        case .title3: .title3
        case .headline: .headline
        case .subheadline: .subheadline
        case .callout: .callout
        case .footnote: .footnote
        case .caption: .caption1
        case .caption2: .caption2
        default: .body
        }
    }
    #elseif canImport(AppKit)
    private static var nsFontCache: [FontCacheKey: NSFont] = [:]

    static func compositeNSFont(size: CGFloat, weight: Font.Weight = .regular) -> NSFont {
        let boldLatin = usesBoldLatin(weight: weight, size: size)
        let key = FontCacheKey(
            sizeTenths: Int((size * 10).rounded()),
            boldLatin: boldLatin
        )
        if let cached = nsFontCache[key] {
            return cached
        }

        registerBundledFontsIfNeeded()

        let latinPS = boldLatin ? dinBoldPS : dinRegularPS
        let chineseDesc = NSFontDescriptor(fontAttributes: [
            .name: relayChinesePS,
            .size: size
        ])
        let baseDesc = NSFontDescriptor(fontAttributes: [
            .name: latinPS,
            .size: size,
            NSFontDescriptor.AttributeName(rawValue: kCTFontCascadeListAttribute as String): [chineseDesc]
        ])
        let built = NSFont(descriptor: baseDesc, size: size)
            ?? NSFont(name: relayChinesePS, size: size)
            ?? NSFont.systemFont(ofSize: size)
        nsFontCache[key] = built
        return built
    }

    static func compositeFont(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        Font(compositeNSFont(size: size, weight: weight))
    }

    static func compositeFont(_ textStyle: Font.TextStyle, weight: Font.Weight = .regular) -> Font {
        let pointSize: CGFloat = switch textStyle {
        case .largeTitle: 26
        case .title: 22
        case .title2: 18
        case .title3: 16
        case .headline: 15
        case .subheadline: 13
        case .callout: 13.5
        case .footnote: 12
        case .caption: 11.5
        case .caption2: 10.5
        default: 14
        }
        return Font(compositeNSFont(size: pointSize, weight: weight))
    }
    #endif
}

// MARK: - Cross-Platform Dynamic Color Helpers

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let red = Double((hex >> 16) & 0xFF) / 255.0
        let green = Double((hex >> 8) & 0xFF) / 255.0
        let blue = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: alpha)
    }

    static func dynamic(light: UInt32, dark: UInt32) -> Color {
        #if canImport(UIKit)
        Color(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(
                red: CGFloat((hex >> 16) & 0xFF) / 255.0,
                green: CGFloat((hex >> 8) & 0xFF) / 255.0,
                blue: CGFloat(hex & 0xFF) / 255.0,
                alpha: 1.0
            )
        })
        #elseif canImport(AppKit)
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let hex = isDark ? dark : light
            return NSColor(
                srgbRed: CGFloat((hex >> 16) & 0xFF) / 255.0,
                green: CGFloat((hex >> 8) & 0xFF) / 255.0,
                blue: CGFloat(hex & 0xFF) / 255.0,
                alpha: 1.0
            )
        })
        #else
        Color(hex: light)
        #endif
    }
}

// MARK: - Palette Extensions

extension AppColorSchemeMode {
    var preferredColorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    #if canImport(UIKit)
    var userInterfaceStyle: UIUserInterfaceStyle {
        switch self {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
    }
    #endif
}

extension RelayAccentPalette {
    var primaryColor: Color {
        switch self {
        case .relayBlack: Color.dynamic(light: 0x1E1D1A, dark: 0xE6DFCF)
        case .signalRed: Color.dynamic(light: 0xC2242B, dark: 0xEA646A)
        case .signalGreen: Color.dynamic(light: 0x1C7B47, dark: 0x4BC780)
        case .signalAmber: Color.dynamic(light: 0xBD5E15, dark: 0xF09648)
        case .signalBlue: Color.dynamic(light: 0x1B558A, dark: 0x6AAAE4)
        case .maglevTeal: Color.dynamic(light: 0x007482, dark: 0x4FC5D4)
        }
    }

    var onPrimaryColor: Color {
        switch self {
        case .relayBlack: Color.dynamic(light: 0xF5F1E6, dark: 0x1A1916)
        default: Color.dynamic(light: 0xF9F6EE, dark: 0x171613)
        }
    }

    var primaryContainerColor: Color {
        switch self {
        case .relayBlack: Color.dynamic(light: 0xDFD9C9, dark: 0x36332C)
        case .signalRed: Color.dynamic(light: 0xF2DBDA, dark: 0x3E2122)
        case .signalGreen: Color.dynamic(light: 0xD8EBDD, dark: 0x1E3527)
        case .signalAmber: Color.dynamic(light: 0xF2E2D0, dark: 0x3D2A1A)
        case .signalBlue: Color.dynamic(light: 0xD8E5F0, dark: 0x1D2F40)
        case .maglevTeal: Color.dynamic(light: 0xD4EAEB, dark: 0x183438)
        }
    }

    var onPrimaryContainerColor: Color {
        switch self {
        case .relayBlack: Color.dynamic(light: 0x1B1A17, dark: 0xEFEAE0)
        case .signalRed: Color.dynamic(light: 0x7A161B, dark: 0xF6BFC2)
        case .signalGreen: Color.dynamic(light: 0x114E2B, dark: 0xBBE8CC)
        case .signalAmber: Color.dynamic(light: 0x743708, dark: 0xF7CEA8)
        case .signalBlue: Color.dynamic(light: 0x103558, dark: 0xC2DDF4)
        case .maglevTeal: Color.dynamic(light: 0x0A464F, dark: 0xBCE8EE)
        }
    }

    var lampColor: Color {
        switch self {
        case .relayBlack: Color.dynamic(light: 0x26A85E, dark: 0x4CD084)
        case .signalRed: Color.dynamic(light: 0xE0313A, dark: 0xF2686E)
        case .signalGreen: Color.dynamic(light: 0x26A85E, dark: 0x4CD084)
        case .signalAmber: Color.dynamic(light: 0xE2761B, dark: 0xF59F4E)
        case .signalBlue: Color.dynamic(light: 0x2A78BF, dark: 0x6BB0EB)
        case .maglevTeal: Color.dynamic(light: 0x0B95A6, dark: 0x52D1E0)
        }
    }

    var swatchColor: Color { primaryColor }
}

// MARK: - Window Appearance Manager

@MainActor
enum AppAppearanceManager {
    static func apply(_ mode: AppColorSchemeMode) {
        #if canImport(UIKit)
        let style = mode.userInterfaceStyle
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                if window.overrideUserInterfaceStyle != style {
                    window.overrideUserInterfaceStyle = style
                }
                applyStyle(style, to: window.rootViewController)
            }
        }
        #elseif canImport(AppKit)
        switch mode {
        case .system: NSApp?.appearance = nil
        case .light: NSApp?.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp?.appearance = NSAppearance(named: .darkAqua)
        }
        #endif
    }

    #if canImport(UIKit)
    private static func applyStyle(_ style: UIUserInterfaceStyle, to viewController: UIViewController?) {
        guard let vc = viewController else { return }
        if vc.overrideUserInterfaceStyle != style {
            vc.overrideUserInterfaceStyle = style
        }
        for child in vc.children {
            applyStyle(style, to: child)
        }
        if let presented = vc.presentedViewController {
            applyStyle(style, to: presented)
        }
    }
    #endif
}

// MARK: - Unified Shanghai Metro Relay Dispatch Panel Theme

struct AppTheme: Equatable {
    let style: AppDesignStyle
    let relayPalette: RelayAccentPalette
    let gridStyle: RelayGridStyle

    init(preferences: AppPreferences = AppPreferences()) {
        style = preferences.designStyle
        relayPalette = preferences.relayPalette
        gridStyle = preferences.gridStyle
    }

    // Compatibility flags: entire app renders in crisp flat Relay Dispatch Panel chrome (Zero Liquid Glass)
    var isApple: Bool { false }
    var isPixel: Bool { false }
    var isEditorial: Bool { true }
    var isFlatChrome: Bool { true }

    // MARK: - Surface Roles (Inspired by Shanghai Metro Line 1 Domino Mosaic Control Desk)

    /// 浅米色马赛克底板基准色 (Light: #EBE6D8, Dark night-shift: #1E1D1A)
    var canvas: Color {
        Color.dynamic(light: 0xEBE6D8, dark: 0x1E1D1A)
    }

    /// 控制台模块面板块 (Slightly brighter beige tile face sitting above the mosaic base)
    var card: Color {
        Color.dynamic(light: 0xF5F1E6, dark: 0x272521)
    }

    /// 凹陷模块内腔 (Recessed inner beige tile cavity)
    var surfaceContainer: Color {
        Color.dynamic(light: 0xE5DFD0, dark: 0x1B1A17)
    }

    /// 按钮 / 高对比凹槽面
    var surfaceContainerHigh: Color {
        Color.dynamic(light: 0xDCD5C4, dark: 0x312F29)
    }

    var topAppBarSurface: Color {
        canvas
    }

    var navigationBarSurface: Color {
        Color.dynamic(light: 0xE7E1D2, dark: 0x21201C)
    }

    /// 主色调（继电炭黑 / 信号红 / 开通绿 / 限速琥珀 / 调度蓝）
    var primary: Color {
        relayPalette.primaryColor
    }

    var onPrimary: Color {
        relayPalette.onPrimaryColor
    }

    var primaryContainer: Color {
        relayPalette.primaryContainerColor
    }

    var onPrimaryContainer: Color {
        relayPalette.onPrimaryContainerColor
    }

    var secondaryContainer: Color {
        Color.dynamic(light: 0xE2DCCB, dark: 0x2E2C27)
    }

    var onSecondaryContainer: Color {
        Color.dynamic(light: 0x1D1C19, dark: 0xECE7DB)
    }

    /// 蚀刻说明文字色
    var supportingText: Color {
        Color.dynamic(light: 0x575248, dark: 0xA8A194)
    }

    /// 轨道/铭牌实黑外框色（对应参考图「新閘路」黑框与水平轨道带）
    var panelFrame: Color {
        Color.dynamic(light: 0x24221E, dark: 0x585349)
    }

    /// 轨道黑色横带色
    var trackRail: Color {
        Color.dynamic(light: 0x1B1A17, dark: 0x100F0D)
    }

    /// 拼块次级细刻缝色
    var outlineVariant: Color {
        Color.dynamic(light: 0xB2AA99, dark: 0x3E3B34)
    }

    /// 指示灯亮起主色
    var lampColor: Color {
        relayPalette.lampColor
    }

    // MARK: - Sharp Orthogonal Hardware Corner Radii

    var cardCornerRadius: CGFloat { 4 }
    var innerControlCornerRadius: CGFloat { 3 }
    var pillCornerRadius: CGFloat { 3 }

    // MARK: - Relay Panel Typography Helpers (D-DIN Latin/Digits + Panel12RelayIndustrialR8 Chinese)

    @MainActor
    func displayFont(size: CGFloat, weight: Font.Weight = .bold) -> Font {
        RelayPanelTypography.compositeFont(size: size, weight: weight)
    }

    @MainActor
    func editorialFont(_ textStyle: Font.TextStyle, weight: Font.Weight = .regular) -> Font {
        RelayPanelTypography.compositeFont(textStyle, weight: weight)
    }

    @MainActor
    func bodyFont(_ textStyle: Font.TextStyle, weight: Font.Weight = .regular) -> Font {
        RelayPanelTypography.compositeFont(textStyle, weight: weight)
    }

    @MainActor
    func lightFont(_ textStyle: Font.TextStyle) -> Font {
        RelayPanelTypography.compositeFont(textStyle, weight: .regular)
    }

    @MainActor
    func lightFont(size: CGFloat) -> Font {
        RelayPanelTypography.compositeFont(size: size, weight: .regular)
    }

    @MainActor
    func textFont(
        _ style: Font.TextStyle,
        weight: Font.Weight? = nil,
        monospacedDigits: Bool = false,
        monospaced: Bool = false
    ) -> Font {
        let resolved: Font.Weight = weight ?? .regular
        return RelayPanelTypography.compositeFont(style, weight: resolved)
    }

    @MainActor
    func textFont(
        size: CGFloat,
        weight: Font.Weight = .regular,
        monospacedDigits: Bool = false,
        nonEditorialDesign: Font.Design = .default
    ) -> Font {
        RelayPanelTypography.compositeFont(size: size, weight: weight)
    }
}

private struct AppThemeKey: EnvironmentKey {
    static let defaultValue = AppTheme()
}

extension EnvironmentValues {
    var appTheme: AppTheme {
        get { self[AppThemeKey.self] }
        set { self[AppThemeKey.self] = newValue }
    }
}

// MARK: - Structural Theme Scope

struct ThemedScopeView<Content: View>: View {
    @Environment(CommuteStore.self) private var store
    @ViewBuilder let content: (AppTheme) -> Content

    var body: some View {
        let theme = AppTheme(preferences: store.preferences)
        content(theme)
            .environment(\.appTheme, theme)
            .environment(\.font, theme.bodyFont(.body))
            .tint(theme.primary)
            .preferredColorScheme(store.preferences.colorScheme.preferredColorScheme)
            .environment(\.locale, Locale(identifier: "zh_CN"))
    }
}

// MARK: - Signature Mosaic Relay Tile Grid Background ("浅米色方格花纹背景")

struct RelayMosaicBackground: View {
    @Environment(\.colorScheme) private var colorScheme
    let theme: AppTheme
    var tileSize: CGFloat = 36

    var body: some View {
        let isDark = colorScheme == .dark
        let subtle = theme.gridStyle == .subtle

        Canvas(opaque: true, rendersAsynchronously: false) { context, size in
            // 1. Flat matte light-beige (or night-shift charcoal) base
            let baseColor = isDark ? Color(hex: 0x1E1D1A) : Color(hex: 0xEAE5D8)
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(baseColor))

            let step = max(24, tileSize)
            let cols = Int(ceil(size.width / step)) + 1
            let rows = Int(ceil(size.height / step)) + 1

            // 2. Crisp flat 2D square tile grid lines
            var seamPath = Path()
            for c in 0...cols {
                let x = CGFloat(c) * step
                seamPath.move(to: CGPoint(x: x, y: 0))
                seamPath.addLine(to: CGPoint(x: x, y: size.height))
            }
            for r in 0...rows {
                let y = CGFloat(r) * step
                seamPath.move(to: CGPoint(x: 0, y: y))
                seamPath.addLine(to: CGPoint(x: size.width, y: y))
            }
            let seamColor: Color = isDark
                ? Color(hex: 0x090807).opacity(subtle ? 0.36 : 0.56)
                : Color(hex: 0x332E26).opacity(subtle ? 0.09 : 0.16)
            context.stroke(seamPath, with: .color(seamColor), lineWidth: 0.85)
        }
        .drawingGroup(opaque: true)
        .ignoresSafeArea()
    }
}

// MARK: - Flat Relay Panel Indicator & Hatched Single-Line Progress Bar

/// Flat square colored indicator block matching 「剩余可用次数」 (solid ■ when lit, hollow □ when unlit).
/// Optional `pulse` isolates a gentle live-console breathe strictly inside this leaf view.
struct RelayIndicatorLamp: View {
    @Environment(\.appTheme) private var theme

    let isLit: Bool
    var color: Color = .green
    var size: CGFloat = 7
    var onDarkSurface: Bool = false
    var pulse: Bool = false

    @State private var pulseHigh = true

    var body: some View {
        let resolvedSize = max(5, min(size, 9))
        let unlitStroke: Color = onDarkSurface
            ? Color.white.opacity(0.5)
            : theme.panelFrame.opacity(0.5)

        Rectangle()
            .fill(isLit ? color : Color.clear)
            .opacity(isLit && pulse ? (pulseHigh ? 1.0 : 0.58) : 1.0)
            .frame(width: resolvedSize, height: resolvedSize)
            .overlay {
                if !isLit {
                    Rectangle()
                        .strokeBorder(unlitStroke, lineWidth: 1.0)
                }
            }
            .onAppear {
                if pulse && isLit {
                    withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) {
                        pulseHigh = false
                    }
                }
            }
            .onChange(of: isLit) { _, lit in
                if pulse && lit {
                    pulseHigh = true
                    withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) {
                        pulseHigh = false
                    }
                } else {
                    pulseHigh = true
                }
            }
    }
}

/// Flat single-line architectural progress bar with 45° diagonal hatching for the filled/used region.
/// Animates fill width smoothly via `Animatable` spring interpolation (zero layout jitter).
struct RelayTrackProgressBar: View, Animatable {
    @Environment(\.appTheme) private var theme

    var progress: Double
    var fillColor: Color? = nil
    var slots: Int = 8

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let clamped = min(max(progress, 0), 1)
        let resolvedFill = fillColor ?? theme.lampColor

        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
            let insetRect = rect.insetBy(dx: 0.5, dy: 0.5)

            // Flat base track surface
            context.fill(Path(insetRect), with: .color(theme.card))

            // Filled hatched region
            if clamped > 0.0001 {
                let rawW = insetRect.width * clamped
                let fillW = clamped >= 0.999 ? insetRect.width : min(insetRect.width, max(10, rawW))
                let fillRect = CGRect(
                    x: insetRect.minX,
                    y: insetRect.minY,
                    width: fillW,
                    height: insetRect.height
                )

                // Soft flat under-tint
                context.fill(Path(fillRect), with: .color(resolvedFill.opacity(0.15)))

                // Crisp 45° diagonal hatch lines clipped strictly to fillRect
                context.drawLayer { layer in
                    layer.clip(to: Path(fillRect))
                    var hatch = Path()
                    let spacing: CGFloat = 5.0
                    let h = fillRect.height
                    var x = fillRect.minX - h
                    while x <= fillRect.maxX + h {
                        hatch.move(to: CGPoint(x: x, y: fillRect.maxY))
                        hatch.addLine(to: CGPoint(x: x + h, y: fillRect.minY))
                        x += spacing
                    }
                    layer.stroke(hatch, with: .color(resolvedFill), lineWidth: 1.25)
                }

                // Crisp vertical termination hairline when partially filled
                if clamped < 0.999 {
                    var edge = Path()
                    edge.move(to: CGPoint(x: fillRect.maxX, y: insetRect.minY))
                    edge.addLine(to: CGPoint(x: fillRect.maxX, y: insetRect.maxY))
                    context.stroke(edge, with: .color(resolvedFill), lineWidth: 1.2)
                }
            }

            // Crisp single-line flat outer frame
            context.stroke(Path(insetRect), with: .color(theme.panelFrame), lineWidth: 1.05)
        }
        .frame(height: 10)
    }
}

// MARK: - Theme-Adaptive Flat Surfaces & Controls

extension View {
    func themedPageBackground(_ theme: AppTheme) -> some View {
        self.background(RelayMosaicBackground(theme: theme))
    }

    /// Flat mounted beige relay panel plate with crisp dark single-line frame (zero drop shadow).
    func themedCard(_ theme: AppTheme, cornerRadius: CGFloat? = nil) -> some View {
        let r = min(cornerRadius ?? theme.cardCornerRadius, 4)
        return self
            .background(theme.card, in: RoundedRectangle(cornerRadius: r, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: r, style: .continuous)
                    .strokeBorder(theme.panelFrame, lineWidth: 1.15)
            }
    }

    /// Recessed flat mosaic cell container inside a module plate.
    func themedInnerContainer(_ theme: AppTheme, cornerRadius: CGFloat? = nil) -> some View {
        let r = min(cornerRadius ?? theme.innerControlCornerRadius, 3)
        return self
            .background(theme.surfaceContainer, in: RoundedRectangle(cornerRadius: r, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: r, style: .continuous)
                    .strokeBorder(theme.outlineVariant, lineWidth: 0.9)
            }
    }

    /// Crisp flat hardware status toast bar.
    func themedToastBadge(_ theme: AppTheme) -> some View {
        self
            .foregroundStyle(theme.onPrimary)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(
                theme.primary,
                in: RoundedRectangle(cornerRadius: 2.5, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .strokeBorder(theme.panelFrame, lineWidth: 1.1)
            }
    }
}

/// Flat industrial console pushbutton (primary CTA).
struct ThemedPrimaryButton: View {
    @Environment(\.appTheme) private var theme

    let title: String
    let icon: String
    var height: CGFloat = 38
    var disabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                RelayIndicatorLamp(isLit: !disabled, color: theme.lampColor, size: 7, onDarkSurface: true)
                Image(systemName: icon)
                    .font(.footnote.weight(.semibold))
                Text(title)
                    .font(theme.textFont(.subheadline, weight: .bold))
            }
            .foregroundStyle(theme.onPrimary)
            .frame(maxWidth: .infinity)
            .frame(height: height + 6)
            .background(
                theme.primary,
                in: RoundedRectangle(cornerRadius: 2.5, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .strokeBorder(theme.panelFrame, lineWidth: 1.2)
            }
        }
        .buttonStyle(ThemedPressStyle())
        .disabled(disabled)
        .opacity(disabled ? 0.45 : 1)
    }
}

/// Flat industrial keycap button (`录入次卡` / `选站` / `重置` / `全选本线`).
struct ThemedSmallPillButton: View {
    @Environment(\.appTheme) private var theme

    let title: String
    var icon: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let icon {
                    Image(systemName: icon)
                        .font(.caption2.weight(.semibold))
                }
                Text(title)
                    .font(theme.textFont(.caption, weight: .semibold))
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(
                theme.card,
                in: RoundedRectangle(cornerRadius: 2.5, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .strokeBorder(theme.panelFrame.opacity(0.85), lineWidth: 1.05)
            }
            .contentShape(RoundedRectangle(cornerRadius: 2.5, style: .continuous))
        }
        .buttonStyle(ThemedPressStyle())
    }
}

/// Flat square switch button (38pt swap / 30pt ±1 calibration).
struct ThemedCircleIconButton: View {
    @Environment(\.appTheme) private var theme

    let systemImage: String
    var size: CGFloat = 30
    var disabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(size >= 36 ? .footnote.weight(.semibold) : .caption2.weight(.bold))
                .foregroundStyle(disabled ? theme.supportingText.opacity(0.45) : .primary)
                .frame(width: size, height: size)
                .background(
                    theme.card,
                    in: RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                        .strokeBorder(theme.panelFrame.opacity(disabled ? 0.35 : 0.85), lineWidth: 1.05)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(ThemedPressStyle())
        .disabled(disabled)
    }
}

/// Recessed telemetry cell modeled on relay panel engraved readout blocks.
struct ThemedMetricTile: View {
    @Environment(\.appTheme) private var theme

    let title: String
    let value: String
    let subtitle: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Rectangle()
                    .fill(tint)
                    .frame(width: 6, height: 6)
                Text(title)
                    .font(theme.textFont(.caption2, weight: .medium))
                    .foregroundStyle(theme.supportingText)
                    .lineLimit(1)
            }
            Text(value)
                .font(theme.displayFont(size: 18, weight: .bold))
                .foregroundStyle(theme.relayPalette == .relayBlack ? .primary : theme.primary)
                .minimumScaleFactor(0.78)
                .lineLimit(1)
                .contentTransition(.numericText())
                .animation(.spring(response: 0.34, dampingFraction: 0.84), value: value)
            Text(subtitle)
                .font(theme.textFont(.caption2))
                .foregroundStyle(theme.supportingText)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(
            theme.surfaceContainer,
            in: RoundedRectangle(cornerRadius: 3, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .strokeBorder(theme.panelFrame.opacity(0.72), lineWidth: 1)
        }
    }
}

/// Relay Dispatch Console Top Header Bar with bold horizontal track rail rule & physical indicator lamp.
struct FlatTopHeaderBar<Trailing: View>: View {
    @Environment(\.appTheme) private var theme

    let title: String
    var showBack: Bool = false
    var onBack: (() -> Void)? = nil
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                if showBack, let onBack {
                    Button {
                        AppHaptics.lightTap()
                        onBack()
                    } label: {
                        Image(systemName: "arrow.left")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.primary)
                            .frame(width: 34, height: 34)
                            .background(
                                theme.card,
                                in: RoundedRectangle(cornerRadius: 3, style: .continuous)
                            )
                            .overlay {
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .strokeBorder(theme.panelFrame, lineWidth: 1.1)
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(ThemedPressStyle())
                    .accessibilityLabel("返回")
                } else {
                    RelayIndicatorLamp(isLit: true, color: theme.lampColor, size: 8, pulse: true)
                }

                Text(title)
                    .font(theme.displayFont(size: showBack ? 19 : 23, weight: .bold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                Spacer(minLength: 8)

                HStack(spacing: 6) {
                    trailing()
                }
            }
            .padding(.horizontal, 16)
            .frame(minHeight: showBack ? 50 : 54)

            // Flat single-line horizontal divider rail
            Rectangle()
                .fill(theme.panelFrame)
                .frame(height: 1.5)
        }
        .background(RelayMosaicBackground(theme: theme))
    }
}

struct FlatTopIconButton: View {
    @Environment(\.appTheme) private var theme

    let icon: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button {
            AppHaptics.lightTap()
            action()
        } label: {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(.primary)
                .frame(width: 35, height: 35)
                .background(
                    theme.card,
                    in: RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                        .strokeBorder(theme.panelFrame, lineWidth: 1.05)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(ThemedPressStyle())
        .accessibilityLabel(label)
    }
}

struct ThemedPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.968 : 1.0)
            .opacity(configuration.isPressed ? 0.84 : 1.0)
            .animation(.spring(response: 0.22, dampingFraction: 0.72), value: configuration.isPressed)
    }
}
