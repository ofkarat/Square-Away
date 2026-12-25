// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit

/// The squares in the menu bar. A click opens the panel, a right click the menu.
@MainActor
final class StatusItemController: NSObject {
    private let settings: Settings
    private let panel: PanelController
    private let openWindow: () -> Void
    private let openSettings: () -> Void
    private(set) var item: NSStatusItem?
    private var monitor: Any?

    init(settings: Settings, panel: PanelController, openWindow: @escaping () -> Void, openSettings: @escaping () -> Void) {
        self.settings = settings
        self.panel = panel
        self.openWindow = openWindow
        self.openSettings = openSettings
        super.init()
    }

    /// Called at the launch and when the user turns the sign on or off.
    func update() {
        if settings.showsInMenuBar { if item == nil { create() } } else { remove() }
    }

    private func create() {
        let new = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        new.button?.image = AppImages.squares(height: 15)
        new.button?.setAccessibilityLabel("Square Away")
        new.button?.target = self
        new.button?.action = #selector(press)
        new.button?.sendAction(on: .leftMouseDown)
        // The button must not see a click that opens the menu: the menu takes the end of the click for itself,
        // and the button would wait for it and hold up the whole app.
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            MainActor.assumeIsolated { self?.opensMenu(event) ?? false } ? nil : event
        }
        item = new
    }

    private func remove() {
        guard let old = item else { return }
        panel.close()
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        item = nil
        NSStatusBar.system.removeStatusItem(old)
    }

    // MARK: Clicks

    private func opensMenu(_ event: NSEvent) -> Bool {
        guard let window = item?.button?.window, event.window === window,
              event.type == .rightMouseDown || event.modifierFlags.contains(.control) else { return false }
        showMenu()
        return true
    }

    @objc private func press() {
        let event = NSApp.currentEvent
        guard let button = item?.button, let window = button.window else { return }
        var sign = window.convertToScreen(button.convert(button.bounds, to: nil))
        var screen = window.screen
        // Every display has its own sign: the panel opens under the one that was clicked.
        let mouse = NSEvent.mouseLocation
        if event?.type == .leftMouseDown, let clicked = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }), clicked != screen {
            sign = CGRect(x: mouse.x, y: clicked.visibleFrame.maxY, width: 0, height: 0)
            screen = clicked
        }
        guard let screen = screen ?? NSScreen.main else { return }
        panel.toggle(under: sign, on: screen)
    }

    private func showMenu() {
        panel.close()
        let menu = NSMenu()
        menu.userInterfaceLayoutDirection = Loc.isRightToLeft ? .rightToLeft : .leftToRight
        menu.addItem(withTitle: L("Open Window"), action: #selector(open), keyEquivalent: "").target = self
        menu.addItem(withTitle: L("Settings…"), action: #selector(showSettings), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: L("Quit Square Away"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "").target = NSApp
        // With a menu of its own the item would open it at every click.
        item?.menu = menu
        item?.button?.performClick(nil)
        item?.menu = nil
    }

    @objc private func open() { openWindow() }
    @objc private func showSettings() { openSettings() }
}
