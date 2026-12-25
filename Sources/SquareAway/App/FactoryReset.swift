// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

/// "Reset everything": all that can be chosen is as on the first day again. What was hidden, moved or tidied stays as it is.
@MainActor
enum FactoryReset {
    /// Without a change there is nothing to reset.
    static func isNeeded(_ settings: Settings, _ updates: UpdateController, _ keeper: Housekeeper, opensAtLogin: Bool) -> Bool {
        settings.isChanged || !keeper.planner.tasks.isEmpty || !updates.isAutomatic || opensAtLogin
    }

    static func run(_ settings: Settings, _ updates: UpdateController, _ keeper: Housekeeper, defaults: UserDefaults = AppPaths.defaults) {
        keeper.planner.removeAll()
        settings.reset()
        WindowPlaces.forget(defaults)
        updates.isAutomatic = true
        if LoginItem.isOn { LoginItem.set(false) }
        journal(J("All settings are as on the first day"))
    }
}
