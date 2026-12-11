import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Editable list of apps whose copies are never captured.
struct ExclusionsView: View {
    @ObservedObject var preferences: Preferences
    @State private var selection: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Copies made while these apps are frontmost are never saved.")
                .font(.caption)
                .foregroundStyle(.secondary)

            List(selection: $selection) {
                ForEach(preferences.excludedBundleIDs, id: \.self) { bundleID in
                    ExcludedAppRow(bundleID: bundleID)
                        .tag(bundleID)
                }
            }
            .listStyle(.bordered(alternatesRowBackgrounds: true))
            .frame(minHeight: 140)

            HStack(spacing: 8) {
                Menu {
                    Button("Choose App…") { chooseApps() }
                    Menu("Add Running App") {
                        ForEach(runningApps, id: \.bundleID) { app in
                            Button(app.name) { preferences.addExcludedBundleIDs([app.bundleID]) }
                        }
                    }
                } label: {
                    Image(systemName: "plus")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help(String(localized: "Add App"))
                .accessibilityLabel(Text("Add App"))

                Button {
                    preferences.removeExcludedBundleIDs(selection)
                    selection = []
                } label: {
                    Image(systemName: "minus")
                }
                .buttonStyle(.borderless)
                .disabled(selection.isEmpty)
                .help(String(localized: "Remove Selected Apps"))
                .accessibilityLabel(Text("Remove Selected Apps"))

                Spacer()

                Button("Restore Defaults") {
                    preferences.restoreDefaultExclusions()
                    selection = []
                }
            }
        }
    }

    /// Regular (Dock) apps currently running, except this one.
    private var runningApps: [(bundleID: String, name: String)] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app in
                guard let bundleID = app.bundleIdentifier, bundleID != Bundle.main.bundleIdentifier else { return nil }
                return (bundleID, app.localizedName ?? bundleID)
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func chooseApps() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.prompt = String(localized: "Exclude")
        guard panel.runModal() == .OK else { return }
        let bundleIDs = panel.urls.compactMap { Bundle(url: $0)?.bundleIdentifier }
        preferences.addExcludedBundleIDs(bundleIDs)
    }
}

/// Icon, name and bundle identifier; only the identifier, in gray, if the app is not installed.
private struct ExcludedAppRow: View {
    let bundleID: String

    var body: some View {
        let resolver = AppNameResolver.shared
        if let name = resolver.name(for: bundleID) {
            HStack(spacing: 8) {
                if let icon = resolver.icon(for: bundleID) {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 20, height: 20)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text(name)
                    Text(bundleID)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        } else {
            Text(bundleID)
                .foregroundStyle(.secondary)
                .accessibilityLabel(Text("\(bundleID), not installed"))
        }
    }
}
