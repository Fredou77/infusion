//
//  AppDelegate.swift
//  Infusion
//
//  Inspired by Caffeine (Tomas Franzén, IntelliScape Solutions — MIT License).
//

import AppKit

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItemController: StatusItemController?
    private let settingsWindow = SettingsWindowController()

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) {
            app.run()
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let controller = InfusionController.shared
        statusItemController = StatusItemController(
            controller: controller,
            showSettings: { [weak self] tab in self?.settingsWindow.show(tab: tab) },
            showAbout: { [weak self] in self?.showAbout() }
        )
        controller.start()

        let prefs = Preferences.shared
        if !prefs.hasLaunchedBefore {
            prefs.hasLaunchedBefore = true
            settingsWindow.show(tab: .general)
        }
#if DEBUG
        prepareScreenshot()
#endif
    }

#if DEBUG
    /// `-ScreenshotTab schedule` or `-ScreenshotMenu YES` on the command line, for the App Store pictures.
    private func prepareScreenshot() {
        let defaults = UserDefaults.standard
        if let tab = defaults.string(forKey: "ScreenshotTab") {
            settingsWindow.show(tab: tab == "schedule" ? .schedule : .general)
            NSApp.activate(ignoringOtherApps: true)
        }
        if defaults.bool(forKey: "ScreenshotMenu") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                self?.statusItemController?.showMenu()
            }
        }
    }
#endif

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settingsWindow.show(tab: nil)
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        InfusionController.shared.deactivate()
    }

    private static var creditsText: String {
#if MOUSE
        String(localized: "Keeps your Mac awake, moves the mouse and follows your schedule.\n\nBased on Caffeine by Tomas Franzén and IntelliScape Solutions, released under the MIT License.")
#else
        String(localized: "Keeps your Mac awake and follows your schedule.\n\nBased on Caffeine by Tomas Franzén and IntelliScape Solutions, released under the MIT License.")
#endif
    }

    private func showAbout() {
        AppActivation.bringToFront()
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let credits = NSAttributedString(
            string: Self.creditsText,
            attributes: [
                .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
                .foregroundColor: NSColor.secondaryLabelColor,
                .paragraphStyle: paragraph,
            ]
        )
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
    }
}

enum AppActivation {
    @MainActor
    static func bringToFront() {
        if #available(macOS 14.0, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}
