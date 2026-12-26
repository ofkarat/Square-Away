// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import ApplicationServices

/// The places macOS has for windows itself, with commands in the menu "Window" of every program and with fn, Control and an arrow.
enum SystemTiles {
    /// The space macOS leaves around them, if it does: "Tiled windows have margins" in its settings.
    static var gap: Int {
        guard #available(macOS 15, *) else { return 0 }
        let settings = "com.apple.WindowManager" as CFString
        CFPreferencesAppSynchronize(settings)
        return CFPreferencesCopyAppValue("EnableTiledWindowMargins" as CFString, settings) as? Bool ?? true ? 8 : 0
    }

    /// What the command for a place is called, the same in every language. "Center" of macOS changes no size, so it is none of these.
    static func command(_ layout: WindowLayout) -> String? {
        switch layout {
        case .fill: return "_zoomFill:"
        case .left: return "_zoomLeft:"
        case .right: return "_zoomRight:"
        case .top: return "_zoomTop:"
        case .bottom: return "_zoomBottom:"
        case .topLeft: return "_zoomTopLeft:"
        case .topRight: return "_zoomTopRight:"
        case .bottomLeft: return "_zoomBottomLeft:"
        case .bottomRight: return "_zoomBottomRight:"
        default: return nil
        }
    }

    /// These commands in the menu of a program that is open. Every call goes to that program: never on the main thread.
    struct Menu {
        private var items: [String: AXUIElement] = [:]

        /// Nil: the program has no such menu, or it does not answer.
        init?(_ pid: pid_t) {
            let program = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(program, 1.5)
            guard let bar = Self.value(program, kAXMenuBarAttribute), CFGetTypeID(bar) == AXUIElementGetTypeID() else { return nil }
            // "Window" is the last menu but one; the others may be endless.
            for title in Self.children(bar as! AXUIElement).suffix(4).reversed() {
                let menu = Self.children(title).first.map(Self.children) ?? []
                // The commands stand near the top, some of them one menu deeper. Under them is a list of all windows.
                for item in menu.prefix(40) {
                    if let name = Self.name(item) { items[name] = item }
                    if items.isEmpty { continue }
                    for deeper in Self.children(item).first.map(Self.children) ?? [] { if let name = Self.name(deeper) { items[name] = deeper } }
                    if items.count > 9 { return }
                }
                if !items.isEmpty { return }
            }
            return nil
        }

        /// The program does it with its main window. False: it cannot just now.
        func press(_ command: String) -> Bool {
            guard let item = items[command], Self.value(item, kAXEnabledAttribute) as? Bool != false else { return false }
            return AXUIElementPerformAction(item, kAXPressAction as CFString) == .success
        }

        private static func name(_ item: AXUIElement) -> String? {
            guard let name = value(item, kAXIdentifierAttribute) as? String, name.hasPrefix("_zoom") else { return nil }
            return name
        }

        private static func children(_ element: AXUIElement) -> [AXUIElement] { value(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] }

        private static func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
            var value: CFTypeRef?
            return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
        }
    }
}
