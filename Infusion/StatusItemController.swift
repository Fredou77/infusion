//
//  StatusItemController.swift
//  Infusion
//
//  Click the cup to turn Infusion on or off; right-click (or ⌃/⌥-click) for the menu.
//

import AppKit
import Combine

@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let controller: InfusionController
    private let showSettings: (SettingsTab?) -> Void
    private let showAbout: () -> Void
    private var cancellables = Set<AnyCancellable>()

    init(controller: InfusionController,
         showSettings: @escaping (SettingsTab?) -> Void,
         showAbout: @escaping () -> Void) {
        self.controller = controller
        self.showSettings = showSettings
        self.showAbout = showAbout
        super.init()

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(buttonClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        statusItem.behavior = .terminationOnRemoval
        statusItem.isVisible = true

        controller.objectWillChange
            .merge(with: controller.prefs.objectWillChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateButton() }
            .store(in: &cancellables)
        updateButton()
    }

    // MARK: - Button

    private func updateButton() {
        guard let button = statusItem.button else { return }
        let symbol: String
        if controller.isActive {
#if MOUSE
            let jiggling = controller.prefs.jiggleEnabled && PostEventPermission.isGranted
            symbol = jiggling ? "cup.and.heat.waves.fill" : "cup.and.saucer.fill"
#else
            symbol = "cup.and.saucer.fill"
#endif
        } else {
            symbol = "cup.and.saucer"
        }
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Infusion")
            ?? NSImage(systemSymbolName: controller.isActive ? "cup.and.saucer.fill" : "cup.and.saucer", accessibilityDescription: "Infusion")
        image?.isTemplate = true
        button.image = image
        button.appearsDisabled = controller.isActive && controller.isSuspended

        var tooltip = controller.statusDescription
        if let schedule = controller.scheduleDescription {
            tooltip += "\n" + schedule
        }
        tooltip += "\n" + String(localized: "Click to turn on or off, right-click for more options.")
        button.toolTip = tooltip
        button.setAccessibilityLabel(controller.statusDescription)
    }

    @objc private func buttonClicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let wantsMenu = event?.type == .rightMouseUp
            || event?.modifierFlags.contains(.control) == true
            || event?.modifierFlags.contains(.option) == true
        if wantsMenu {
            showMenu()
        } else {
            controller.toggle()
        }
    }

    func showMenu() {
        statusItem.menu = buildMenu()
        statusItem.button?.performClick(nil)
    }

    func menuDidClose(_ menu: NSMenu) {
        statusItem.menu = nil
    }

    // MARK: - Menu

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false

        let status = NSMenuItem(title: controller.statusDescription, action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)
        if let schedule = controller.scheduleDescription {
            let item = NSMenuItem(title: schedule, action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }
        menu.addItem(.separator())

        let toggleTitle = controller.isActive ? String(localized: "Turn Off") : String(localized: "Turn On")
        menu.addItem(makeItem(toggleTitle, action: #selector(toggleActive)))

        let durationItem = NSMenuItem(title: String(localized: "Turn On For"), action: nil, keyEquivalent: "")
        let durations = NSMenu()
        for minutes in Preferences.durationChoices {
            let item = makeItem(DurationFormat.title(minutes: minutes), action: #selector(activateForDuration(_:)))
            item.tag = minutes
            durations.addItem(item)
            if minutes == 0 { durations.addItem(.separator()) }
        }
        durationItem.submenu = durations
        menu.addItem(durationItem)
        menu.addItem(.separator())

#if MOUSE
        let jiggle = makeItem(String(localized: "Move the Mouse"), action: #selector(toggleJiggle))
        jiggle.state = controller.prefs.jiggleEnabled ? .on : .off
        if controller.prefs.jiggleEnabled && !PostEventPermission.isGranted {
            jiggle.title = String(localized: "Move the Mouse (permission needed)")
        }
        menu.addItem(jiggle)
#endif

        let schedule = makeItem(String(localized: "Follow Schedule"), action: #selector(toggleSchedule))
        schedule.state = controller.prefs.scheduleEnabled ? .on : .off
        menu.addItem(schedule)
        menu.addItem(.separator())

        let settings = makeItem(String(localized: "Settings…"), action: #selector(openSettings))
        settings.keyEquivalent = ","
        menu.addItem(settings)
        menu.addItem(makeItem(String(localized: "About Infusion"), action: #selector(openAbout)))
        menu.addItem(.separator())
        let quit = makeItem(String(localized: "Quit Infusion"), action: #selector(quit))
        quit.keyEquivalent = "q"
        menu.addItem(quit)
        return menu
    }

    private func makeItem(_ title: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    // MARK: - Actions

    @objc private func toggleActive() {
        controller.toggle()
    }

    @objc private func activateForDuration(_ sender: NSMenuItem) {
        controller.activate(minutes: sender.tag)
    }

#if MOUSE
    @objc private func toggleJiggle() {
        let prefs = controller.prefs
        if prefs.jiggleEnabled && !PostEventPermission.isGranted {
            // Checked but not allowed yet: help the user grant the permission.
            PostEventPermission.request()
            showSettings(.mouse)
            return
        }
        prefs.jiggleEnabled.toggle()
        if prefs.jiggleEnabled && !PostEventPermission.isGranted {
            PostEventPermission.request()
        }
    }
#endif

    @objc private func toggleSchedule() {
        let prefs = controller.prefs
        prefs.scheduleEnabled.toggle()
        if prefs.scheduleEnabled && !prefs.scheduleRanges.contains(where: { $0.isEnabled && !$0.weekdays.isEmpty }) {
            showSettings(.schedule)
        }
    }

    @objc private func openSettings() {
        showSettings(nil)
    }

    @objc private func openAbout() {
        showAbout()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
