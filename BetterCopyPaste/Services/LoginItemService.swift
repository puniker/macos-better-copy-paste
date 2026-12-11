import ServiceManagement

/// Registers the app as a login item with `SMAppService.mainApp` (macOS 13+).
@MainActor
final class LoginItemService {
    enum State: Equatable {
        case enabled
        case disabled
        /// Registered, but the user must approve it in System Settings > General > Login Items.
        case requiresApproval
    }

    var state: State {
        switch SMAppService.mainApp.status {
        case .enabled:
            return .enabled
        case .requiresApproval:
            return .requiresApproval
        case .notRegistered, .notFound:
            return .disabled
        @unknown default:
            return .disabled
        }
    }

    /// Registers or unregisters the app. Throws the system error so the caller can show it.
    func setEnabled(_ enabled: Bool) throws {
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }

    func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
