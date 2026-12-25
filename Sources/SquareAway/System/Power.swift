// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation
import IOKit.ps

/// Tells when the Mac is plugged in or goes on battery.
@MainActor
final class Power {
    private var source: CFRunLoopSource?
    private var isPluggedIn = Power.isPluggedInNow
    private let changed: (Bool) -> Void

    init(changed: @escaping (Bool) -> Void) {
        self.changed = changed
        source = IOPSNotificationCreateRunLoopSource({ me in
            guard let me else { return }
            MainActor.assumeIsolated { Unmanaged<Power>.fromOpaque(me).takeUnretainedValue().look() }
        }, Unmanaged.passUnretained(self).toOpaque())?.takeRetainedValue()
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode) }
    }

    /// macOS tells about every percent of the battery too.
    private func look() {
        let now = Self.isPluggedInNow
        guard now != isPluggedIn else { return }
        isPluggedIn = now
        changed(now)
    }

    private static var isPluggedInNow: Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return true }
        return IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? != kIOPMBatteryPowerKey
    }
}
