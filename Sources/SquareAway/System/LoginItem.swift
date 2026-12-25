// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit
import ServiceManagement

/// "Open at login". macOS keeps the switch, Square Away only shows and changes it.
@MainActor
enum LoginItem {
    static var isOn: Bool { [.enabled, .requiresApproval].contains(SMAppService.mainApp.status) }
    /// The user has turned Square Away off in System Settings: only there it can be turned on again.
    static var needsApproval: Bool { SMAppService.mainApp.status == .requiresApproval }

    static func set(_ on: Bool) {
        guard !DryRun.isOn else { return journal(on ? J("Square Away would open at login from now on") : J("Square Away would no longer open at login")) }
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            journal(J("\"Open at login\" could not be changed: %@", error.localizedDescription))
        }
    }

    /// macOS marks the first event of a program it opens at login. What it brings back from the last session comes from loginwindow.
    static func opened(by event: NSAppleEventDescriptor?) -> Bool {
        guard let event, [AEEventID(kAEOpenApplication), AEEventID(kAEReopenApplication)].contains(event.eventID) else { return false }
        if event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem) { return true }
        guard let sender = event.attributeDescriptor(forKeyword: AEKeyword(keySenderPIDAttr))?.int32Value, sender > 0 else { return false }
        return NSRunningApplication(processIdentifier: sender)?.bundleIdentifier == "com.apple.loginwindow"
    }
}
