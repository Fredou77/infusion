//
//  SettingsView.swift
//  Infusion
//

import AppKit
import Combine
import ServiceManagement
import SwiftUI

enum SettingsTab: Hashable {
    case general
#if MOUSE
    case mouse
#endif
    case schedule
}

@MainActor
final class SettingsModel: ObservableObject {
    @Published var tab: SettingsTab = .general
}

@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let model = SettingsModel()

    func show(tab: SettingsTab?) {
        if let tab { model.tab = tab }
        if window == nil {
            let hosting = NSHostingController(rootView: SettingsView(model: model))
            hosting.sizingOptions = .preferredContentSize
            let window = NSWindow(contentViewController: hosting)
            window.title = String(localized: "Infusion Settings")
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.setContentSize(hosting.view.fittingSize) // SwiftUI sizes it later, too late for centering
            window.center()
            self.window = window
        }
        AppActivation.bringToFront()
        window?.makeKeyAndOrderFront(nil)
    }

    /// Lets go of the views, so that nothing keeps refreshing behind a closed window.
    func windowWillClose(_ notification: Notification) {
        window = nil
    }
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        TabView(selection: $model.tab) {
            GeneralSettingsView()
                .tabItem { Label("General", systemImage: "gearshape") }
                .tag(SettingsTab.general)
#if MOUSE
            MouseSettingsView()
                .tabItem { Label("Mouse", systemImage: "cursorarrow.motionlines") }
                .tag(SettingsTab.mouse)
#endif
            ScheduleSettingsView()
                .tabItem { Label("Schedule", systemImage: "calendar.badge.clock") }
                .tag(SettingsTab.schedule)
        }
        .frame(width: 540, height: 470)
        .padding(.top, 4)
    }
}

// MARK: - General

struct GeneralSettingsView: View {
    @ObservedObject private var prefs = Preferences.shared
    @State private var launchAtLogin = LoginItem.isRegistered
    @State private var loginError: String?
    @State private var loginNeedsApproval = LoginItem.requiresApproval

    var body: some View {
        Form {
            Section {
                Toggle("Open Infusion at login", isOn: Binding(
                    get: { launchAtLogin },
                    set: { newValue in
                        loginError = LoginItem.setEnabled(newValue)
                        refreshLoginItem()
                    }
                ))
                if loginNeedsApproval {
                    HStack {
                        Text("macOS is waiting for your approval in Login Items.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                    }
                }
                if let loginError {
                    Text(verbatim: loginError)
                        .font(.callout)
                        .foregroundStyle(.red)
                }
                Toggle("Turn Infusion on when it opens", isOn: $prefs.activateOnLaunch)
            }

            Section {
                Picker("A click on the cup keeps the Mac awake", selection: $prefs.defaultDurationMinutes) {
                    ForEach(Preferences.durationChoices, id: \.self) { minutes in
                        Text(DurationFormat.title(minutes: minutes)).tag(minutes)
                    }
                }
                Toggle(isOn: $prefs.allowDisplaySleep) {
                    Text("Let the display turn off")
                    Text("The Mac stays awake but the screen can go dark.")
                }
#if MOUSE
                if prefs.allowDisplaySleep && prefs.jiggleEnabled {
                    MouseKeepsDisplayOnNote()
                }
#endif
            }

            Section {
                clickHelp
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: refreshLoginItem)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshLoginItem() // back from System Settings
        }
    }

    private var clickHelp: Text {
#if MOUSE
        Text("Click the cup in the menu bar to turn Infusion on or off. Right-click it (or Control-click) for durations, mouse movement and the schedule.")
#else
        Text("Click the cup in the menu bar to turn Infusion on or off. Right-click it (or Control-click) for durations and the schedule.")
#endif
    }

    private func refreshLoginItem() {
        launchAtLogin = LoginItem.isRegistered
        loginNeedsApproval = LoginItem.requiresApproval
    }
}

#if MOUSE
/// Shown when "Let the display turn off" and "Move the mouse" are both on.
struct MouseKeepsDisplayOnNote: View {
    var body: some View {
        Label("Moving the mouse also keeps the display on. To let the screen go dark, turn off the mouse movement.", systemImage: "exclamationmark.triangle")
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Mouse

struct MouseSettingsView: View {
    @ObservedObject private var prefs = Preferences.shared
    @State private var permissionGranted = PostEventPermission.isGranted
    private let refresh = Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $prefs.jiggleEnabled) {
                    Text("Move the mouse while Infusion is on")
                    Text("A tiny movement, out and straight back, so Teams, Slack or a remote session don't mark you as away.")
                }
                if prefs.allowDisplaySleep && prefs.jiggleEnabled {
                    MouseKeepsDisplayOnNote()
                }
            }

            Section {
                Picker("Move it after", selection: $prefs.jiggleIntervalSeconds) {
                    ForEach(Preferences.jiggleIntervalChoices, id: \.self) { seconds in
                        Text(DurationFormat.shortTitle(seconds: seconds)).tag(seconds)
                    }
                }
                LabeledContent("Distance") {
                    HStack {
                        Slider(
                            value: Binding(
                                get: { Double(prefs.jiggleDistance) },
                                set: { prefs.jiggleDistance = Int($0.rounded()) }
                            ),
                            in: 1...20,
                            step: 1
                        )
                        .frame(width: 180)
                        Text(verbatim: "\(prefs.jiggleDistance) px")
                            .monospacedDigit()
                            .frame(width: 44, alignment: .trailing)
                    }
                }
                Toggle(isOn: $prefs.jiggleOnlyWhenIdle) {
                    Text("Only when I'm away")
                    Text("Waits until the mouse and keyboard have been idle for the chosen time, so it never gets in your way.")
                }
            }
            .disabled(!prefs.jiggleEnabled)

            Section("Permission") {
                HStack(alignment: .firstTextBaseline) {
                    Image(systemName: permissionGranted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(permissionGranted ? .green : .orange)
                    if permissionGranted {
                        Text("Infusion is allowed to move the pointer.")
                    } else {
                        Text("Infusion needs permission to move the pointer: Privacy & Security › System & App Protection Override (macOS 27.3 or later) or Accessibility (earlier versions).")
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    if !permissionGranted {
                        Button("Allow…") { PostEventPermission.request() }
                    }
                }
                HStack {
                    Text("Check that the pointer moves:")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Test") { InfusionController.shared.jiggler.jiggle(by: 25) }
                        .disabled(!permissionGranted)
                }
            }
        }
        .formStyle(.grouped)
        .onReceive(refresh) { _ in permissionGranted = PostEventPermission.isGranted }
    }
}
#endif

// MARK: - Schedule

struct ScheduleSettingsView: View {
    @ObservedObject private var prefs = Preferences.shared
    @ObservedObject private var controller = InfusionController.shared

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $prefs.scheduleEnabled) {
                    Text("Turn Infusion on automatically")
                    Text("Infusion turns on when a range starts and off when it ends.")
                }
                if let description = controller.scheduleDescription {
                    Label(description, systemImage: "clock")
                        .foregroundStyle(.secondary)
                } else if prefs.scheduleEnabled && controller.isActive && controller.source == .schedule {
                    Label(controller.statusDescription, systemImage: "clock.fill")
                        .foregroundStyle(.secondary)
                }
            }

            Section("Time Ranges") {
                ForEach(prefs.scheduleRanges) { range in
                    ScheduleRangeRow(range: binding(for: range.id)) {
                        prefs.scheduleRanges.removeAll { $0.id == range.id }
                    }
                }
                if prefs.scheduleRanges.isEmpty {
                    Text("No time range yet.")
                        .foregroundStyle(.secondary)
                }
                Button {
                    prefs.scheduleRanges.append(ScheduleRange())
                } label: {
                    Label("Add a Time Range", systemImage: "plus")
                }
            }
            .disabled(!prefs.scheduleEnabled)

            Section {
                Text("If you turn Infusion off during a range, it stays off until the next one. If you turn it on yourself, it stays on after the range ends.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
    }

    private func binding(for id: UUID) -> Binding<ScheduleRange> {
        Binding(
            get: { prefs.scheduleRanges.first { $0.id == id } ?? ScheduleRange(id: id) },
            set: { newValue in
                if let index = prefs.scheduleRanges.firstIndex(where: { $0.id == id }) {
                    prefs.scheduleRanges[index] = newValue
                }
            }
        )
    }
}

struct ScheduleRangeRow: View {
    @Binding var range: ScheduleRange
    var onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Toggle("", isOn: $range.isEnabled)
                    .labelsHidden()
                    .toggleStyle(.checkbox)
                Text("From")
                DatePicker("From", selection: Self.dateBinding($range.startMinutes), displayedComponents: .hourAndMinute)
                    .labelsHidden()
                Text("to")
                DatePicker("to", selection: Self.dateBinding($range.endMinutes), displayedComponents: .hourAndMinute)
                    .labelsHidden()
                Group {
                    if range.startMinutes == range.endMinutes {
                        Text("(24 h)")
                    } else if range.isOvernight {
                        Text("(next day)")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                Spacer()
                Button(role: .destructive, action: onDelete) {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .help("Delete this range")
            }
            WeekdayPicker(selection: $range.weekdays)
        }
        .padding(.vertical, 2)
        .opacity(range.isEnabled ? 1 : 0.5)
    }

    private static func dateBinding(_ minutes: Binding<Int>) -> Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(bySettingHour: minutes.wrappedValue / 60,
                                      minute: minutes.wrappedValue % 60,
                                      second: 0, of: Date()) ?? Date()
            },
            set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                minutes.wrappedValue = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            }
        )
    }
}

struct WeekdayPicker: View {
    @Binding var selection: Set<Int>

    private var calendar: Calendar { .current }

    /// Calendar weekdays (1 = Sunday) starting on the user's first day of the week.
    private var orderedWeekdays: [Int] {
        (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 + 1 }
    }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(orderedWeekdays, id: \.self) { weekday in
                let isOn = selection.contains(weekday)
                Button {
                    if isOn { selection.remove(weekday) } else { selection.insert(weekday) }
                } label: {
                    Text(calendar.shortStandaloneWeekdaySymbols[weekday - 1])
                        .font(.caption.weight(.medium))
                        .frame(width: 40, height: 22)
                        .foregroundStyle(isOn ? Color.white : Color.primary)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(isOn ? Color.accentColor : Color.secondary.opacity(0.15))
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .help(calendar.standaloneWeekdaySymbols[weekday - 1])
            }
            Spacer(minLength: 8)
            Menu {
                Button("Weekdays") { selection = [2, 3, 4, 5, 6] }
                Button("Weekend") { selection = [1, 7] }
                Button("Every Day") { selection = Set(1...7) }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.button)
            .buttonStyle(.borderless)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Quick choices")
        }
    }
}

// MARK: - Login item

enum LoginItem {
    /// On, or on and waiting for the user's approval.
    static var isRegistered: Bool { SMAppService.mainApp.status == .enabled || requiresApproval }
    static var requiresApproval: Bool { SMAppService.mainApp.status == .requiresApproval }

    /// Returns an error message if macOS refused the change.
    static func setEnabled(_ enabled: Bool) -> String? {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            // Registering also throws when approval is pending, which has its own message.
            if enabled && requiresApproval { return nil }
            return error.localizedDescription
        }
        return nil
    }
}
