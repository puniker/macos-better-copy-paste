import AppKit
import Combine
import KeyboardShortcuts
import SwiftUI

/// State and actions of the settings window that do not live in `Preferences`: login item and
/// Accessibility status, plus the actions that need app services.
@MainActor
final class SettingsModel: ObservableObject {
    static let accessibilityRefreshInterval: TimeInterval = 1.5
    static let sourceCodeURL = URL(string: "https://github.com/puniker/macos-better-copy-paste")
    static let accessibilitySettingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")

    let preferences: Preferences
    @Published private(set) var isAccessibilityGranted = false
    @Published private(set) var loginItemState: LoginItemService.State = .disabled
    @Published private(set) var loginItemError: String?

    private let loginItems: LoginItemService
    private let isAccessibilityTrusted: () -> Bool
    private let clearHistory: () -> Void
    private var timer: Timer?
    private var activationObservation: AnyCancellable?

    init(
        preferences: Preferences,
        loginItems: LoginItemService,
        isAccessibilityTrusted: @escaping () -> Bool = { AXIsProcessTrusted() },
        clearHistory: @escaping () -> Void
    ) {
        self.preferences = preferences
        self.loginItems = loginItems
        self.isAccessibilityTrusted = isAccessibilityTrusted
        self.clearHistory = clearHistory
    }

    // MARK: Status refresh

    /// Refreshes now, when the app becomes active and periodically while the window is open.
    func startMonitoring() {
        refresh()
        guard timer == nil else { return }
        let timer = Timer(timeInterval: Self.accessibilityRefreshInterval, repeats: true) { [weak self] _ in
            guard let self else { return }
            MainActor.assumeIsolated { self.refreshAccessibility() }
        }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        activationObservation = NotificationCenter.default
            .publisher(for: NSApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
    }

    func stopMonitoring() {
        timer?.invalidate()
        timer = nil
        activationObservation = nil
    }

    private func refresh() {
        refreshAccessibility()
        loginItemState = loginItems.state
    }

    private func refreshAccessibility() {
        let granted = isAccessibilityTrusted()
        if granted != isAccessibilityGranted {
            isAccessibilityGranted = granted
        }
    }

    // MARK: Actions

    var isLaunchAtLoginOn: Bool {
        loginItemState != .disabled
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try loginItems.setEnabled(enabled)
            loginItemError = nil
        } catch {
            loginItemError = String(localized: "Could not change the login item: \(error.localizedDescription)")
        }
        // Always reflect the real state, whatever happened.
        loginItemState = loginItems.state
    }

    func openLoginItemsSettings() {
        loginItems.openSystemSettings()
    }

    func requestAccessibility() {
        PasteService.requestAccessibilityPermission()
        if let url = Self.accessibilitySettingsURL {
            NSWorkspace.shared.open(url)
        }
    }

    func confirmAndClearHistory() {
        clearHistory()
    }

    func openSourceCode() {
        if let url = Self.sourceCodeURL {
            NSWorkspace.shared.open(url)
        }
    }

    var versionDescription: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return String(localized: "Version \(version) (\(build))")
    }
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject var preferences: Preferences

    var body: some View {
        Form {
            generalSection
            historySection
            pastingSection
            Section("Excluded Apps") {
                ExclusionsView(preferences: preferences)
            }
            footer
        }
        .formStyle(.grouped)
        .onAppear { model.startMonitoring() }
        .onDisappear { model.stopMonitoring() }
    }

    // MARK: General

    private var generalSection: some View {
        Section("General") {
            KeyboardShortcuts.Recorder(for: .togglePanel) {
                Text("Show history")
            }

            VStack(alignment: .leading, spacing: 4) {
                Toggle("Show menu bar icon", isOn: $preferences.showMenuBarIcon)
                note("If hidden, open Better Copy Paste again from Finder or Spotlight to reach these settings.")
            }

            VStack(alignment: .leading, spacing: 4) {
                Toggle("Launch at login", isOn: Binding(
                    get: { model.isLaunchAtLoginOn },
                    set: { model.setLaunchAtLogin($0) }
                ))
                if model.loginItemState == .requiresApproval {
                    HStack {
                        note("Approve Better Copy Paste in System Settings to launch it at login.")
                        Spacer()
                        Button("Open Login Items…") { model.openLoginItemsSettings() }
                    }
                }
                if let error = model.loginItemError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // MARK: History

    private var historySection: some View {
        Section("History") {
            VStack(alignment: .leading, spacing: 4) {
                Toggle("Keep history after restart", isOn: $preferences.keepHistory)
                note("When off, the whole history, pinned entries included, is deleted every time the app starts.")
            }

            VStack(alignment: .leading, spacing: 4) {
                LabeledContent("Maximum entries") {
                    numberField(
                        value: $preferences.historyLimit,
                        range: Preferences.historyLimitRange,
                        step: 10,
                        title: "Maximum entries"
                    )
                }
                note("Applies on the next copy.")
            }

            LabeledContent("Maximum image size") {
                HStack(spacing: 4) {
                    numberField(
                        value: $preferences.maxImageMB,
                        range: Preferences.maxImageMBRange,
                        step: 1,
                        title: "Maximum image size in megabytes"
                    )
                    Text("MB")
                }
            }

            HStack {
                note("Pinned entries are kept.")
                Spacer()
                Button("Clear History…") { model.confirmAndClearHistory() }
            }
        }
    }

    private func numberField(
        value: Binding<Int>,
        range: ClosedRange<Int>,
        step: Int,
        title: LocalizedStringKey
    ) -> some View {
        // Out-of-range values are clamped by `Preferences` when committed.
        HStack(spacing: 4) {
            TextField(title, value: value, format: .number.grouping(.never))
                .labelsHidden()
                .multilineTextAlignment(.trailing)
                .frame(width: 64)
            Stepper(title, value: value, in: range, step: step)
                .labelsHidden()
        }
    }

    // MARK: Pasting

    private var pastingSection: some View {
        Section("Pasting") {
            HStack {
                if model.isAccessibilityGranted {
                    Label {
                        Text("Accessibility access granted")
                    } icon: {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    }
                } else {
                    Label {
                        Text("Accessibility access not granted")
                    } icon: {
                        Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
                    }
                    Spacer()
                    Button("Grant Access…") { model.requestAccessibility() }
                }
            }
            note("With access, picking an entry pastes it into the frontmost app. Without it, the entry is only copied and you paste it with ⌘V.")
            note("After updating the app you may need to remove it from the Accessibility list and add it again.")
        }
    }

    // MARK: Footer

    private var footer: some View {
        Section {
            HStack {
                Text(model.versionDescription)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Source code") { model.openSourceCode() }
                    .buttonStyle(.link)
            }
        }
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
