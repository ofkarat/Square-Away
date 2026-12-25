// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import ApplicationServices

/// A window of another program reached directly, with the full permission. Every call goes to that program and may take a
/// moment: never on the main thread.
struct AXWindow {
    let element: AXUIElement
    let pid: pid_t

    // MARK: Values

    private func value(_ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    private func bool(_ name: String) -> Bool { value(name) as? Bool ?? false }
    var title: String { value(kAXTitleAttribute) as? String ?? "" }
    var isMinimized: Bool { bool(kAXMinimizedAttribute) }
    var isFullScreen: Bool { bool("AXFullScreen") }

    var frame: CGRect? {
        guard let place = value(kAXPositionAttribute), let size = value(kAXSizeAttribute),
              CFGetTypeID(place) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero, extent = CGSize.zero
        guard AXValueGetValue(place as! AXValue, .cgPoint, &origin), AXValueGetValue(size as! AXValue, .cgSize, &extent) else { return nil }
        return CGRect(origin: origin, size: extent)
    }

    /// A window the user works with; dialogs, palettes and the like stay where they are.
    var isOrdinary: Bool {
        let kind = value(kAXSubroleAttribute) as? String ?? ""
        return kind == kAXStandardWindowSubrole || (kind == kAXDialogSubrole && !bool(kAXModalAttribute) && value(kAXMinimizeButtonAttribute) != nil)
    }

    // MARK: Changes

    @discardableResult
    private func set(_ name: String, _ value: CFTypeRef) -> Bool { AXUIElementSetAttributeValue(element, name as CFString, value) == .success }

    private func move(to origin: CGPoint) {
        var origin = origin
        if let value = AXValueCreate(.cgPoint, &origin) { set(kAXPositionAttribute, value) }
    }

    private func set(size: CGSize) {
        var size = size
        if let value = AXValueCreate(.cgSize, &size) { set(kAXSizeAttribute, value) }
    }

    /// Gives the window its place. One that cannot take the size stands in the middle of it, or at its corner.
    func place(_ goal: WindowGoal) {
        for _ in 0..<2 {
            // First to the corner: next to an edge macOS would cut the size.
            move(to: goal.place.origin)
            set(size: goal.place.size)
            set(size: goal.place.size)
            guard let size = frame?.size else { return }
            let target = goal.origin(for: size)
            move(to: target)
            if frame?.origin.isNear(target, 5) == true { return }
            usleep(60_000)
        }
    }

    func bringBack() { set(kAXMinimizedAttribute, kCFBooleanFalse) }

    /// False: the window does not listen.
    func leaveFullScreen() -> Bool {
        guard set("AXFullScreen", kCFBooleanFalse) else { return false }
        for _ in 0..<60 where isFullScreen { usleep(50_000) }
        return !isFullScreen
    }

    // MARK: All windows

    private static func program(_ pid: pid_t) -> AXUIElement {
        let program = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(program, 1.5)
        return program
    }

    /// A window of a program in full screen. The list of the windows names only those on the desktop in front, but the main window
    /// is known wherever it is.
    static func fullScreen(_ pid: pid_t) -> AXWindow? {
        let program = program(pid)
        let main = [kAXMainWindowAttribute, kAXFocusedWindowAttribute].compactMap { name -> AXWindow? in
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(program, name as CFString, &value) == .success, let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
            return AXWindow(element: value as! AXUIElement, pid: pid)
        }
        return (main + (all(pid) ?? [])).first(where: \.isFullScreen)
    }

    /// The windows of a program on the desktop in front, minimized ones included. Nil: the program does not answer.
    static func all(_ pid: pid_t) -> [AXWindow]? {
        let program = program(pid)
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(program, kAXWindowsAttribute as CFString, &value)
        guard error == .success else { return error == .noValue ? [] : nil }
        return (value as? [AXUIElement] ?? []).map { AXWindow(element: $0, pid: pid) }
    }

    /// Some programs move their windows slowly while this mark for assistive programs is set.
    static func withoutAnimation(_ pid: pid_t, _ body: () -> Void) {
        let program = program(pid), name = "AXEnhancedUserInterface" as CFString
        var value: CFTypeRef?
        let isSet = AXUIElementCopyAttributeValue(program, name, &value) == .success && value as? Bool == true
        if isSet { AXUIElementSetAttributeValue(program, name, kCFBooleanFalse) }
        body()
        if isSet { AXUIElementSetAttributeValue(program, name, kCFBooleanTrue) }
    }
}
