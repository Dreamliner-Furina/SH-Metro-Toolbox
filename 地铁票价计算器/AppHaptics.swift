import Foundation
#if canImport(UIKit)
import UIKit
#endif

@MainActor
enum AppHaptics {
    #if canImport(UIKit)
    private static let selectionGenerator = UISelectionFeedbackGenerator()
    private static let lightImpact = UIImpactFeedbackGenerator(style: .light)
    private static let mediumImpact = UIImpactFeedbackGenerator(style: .medium)
    private static let softImpact = UIImpactFeedbackGenerator(style: .soft)
    private static let notificationGenerator = UINotificationFeedbackGenerator()
    #endif

    private static var lastScrubTickAt: Date = .distantPast

    static var didRecentlyScrub: Bool {
        Date().timeIntervalSince(lastScrubTickAt) < 0.25
    }

    static func selection() {
        #if canImport(UIKit)
        selectionGenerator.prepare()
        selectionGenerator.selectionChanged()
        #endif
    }

    static func tabSwitch() {
        #if canImport(UIKit)
        selectionGenerator.prepare()
        selectionGenerator.selectionChanged()
        #endif
    }

    static func prepareScrub() {
        #if canImport(UIKit)
        selectionGenerator.prepare()
        #endif
    }

    static func scrubTick() {
        lastScrubTickAt = Date()
        #if canImport(UIKit)
        selectionGenerator.selectionChanged()
        selectionGenerator.prepare()
        #endif
    }

    static func lightTap() {
        #if canImport(UIKit)
        lightImpact.prepare()
        lightImpact.impactOccurred(intensity: 0.55)
        #endif
    }

    static func softTap() {
        #if canImport(UIKit)
        softImpact.prepare()
        softImpact.impactOccurred(intensity: 0.5)
        #endif
    }

    static func styleSwitch() {
        #if canImport(UIKit)
        mediumImpact.prepare()
        mediumImpact.impactOccurred(intensity: 0.65)
        #endif
    }

    static func primaryAction() {
        #if canImport(UIKit)
        mediumImpact.prepare()
        mediumImpact.impactOccurred(intensity: 0.78)
        #endif
    }

    static func success() {
        #if canImport(UIKit)
        notificationGenerator.prepare()
        notificationGenerator.notificationOccurred(.success)
        #endif
    }

    static func backupDone() {
        #if canImport(UIKit)
        notificationGenerator.prepare()
        notificationGenerator.notificationOccurred(.success)
        #endif
    }
}
