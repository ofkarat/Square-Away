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

    /// The number macOS gives to the window. It is not in the documentation, so it is looked up; without it the place has to do.
    private static let number: (@convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError)? = {
        guard let place = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_AXUIElementGetWindow") else { return nil }
        return unsafeBitCast(place, to: (@convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError).self)
    }()

    var id: CGWindowID? {
        var id: CGWindowID = 0
        return Self.number?(element, &id) == .success && id != 0 ? id : nil
    }

    /// Which of these windows is the one with this number, or at least the one at this place.
    static func find(_ id: CGWindowID, _ frame: CGRect, _ windows: [AXWindow]) -> Int? {
        windows.firstIndex { $0.id == id } ?? windows.firstIndex { $0.id == nil && $0.frame?.isNear(frame, 3) == true }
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

    /// Some windows never change their size, like the one of Calculator.
    var isElastic: Bool {
        var isElastic = DarwinBoolean(true)
        return AXUIElementIsAttributeSettable(element, kAXSizeAttribute as CFString, &isElastic) != .success || isElastic.boolValue
    }

    /// To another display, and not larger than what is free there.
    func cross(_ goal: WindowGoal) {
        let size = goal.window.frame.size, room = goal.area?.size ?? goal.place.size
        if size.width > room.width || size.height > room.height { set(size: CGSize(width: min(size.width, room.width), height: min(size.height, room.height))) }
        move(to: goal.place.origin)
    }

    /// Gives the window its place. One that cannot take the size keeps its own and stands where it belongs all the same.
    func place(_ goal: WindowGoal) {
        let isElastic = isElastic
        var last: CGSize?
        for _ in 0..<(goal.isAbroad ? 4 : 2) {
            if isElastic {
                // First to the corner: next to an edge macOS would cut the size.
                move(to: goal.place.origin)
                set(size: goal.place.size)
                set(size: goal.place.size)
            }
            guard let size = frame?.size else { return }
            let target = goal.origin(for: size)
            move(to: target)
            // One that has just come from another display may have been cut at the borders of the old one. If it gives the same size twice, it has no other.
            let isCut = goal.isAbroad && isElastic && !size.isNear(goal.place.size) && last?.isNear(size) != true
            if !isCut, frame?.origin.isNear(target, 5) == true { return }
            last = size
            usleep(isCut ? 120_000 : 60_000)
        }
    }

    func bringBack() { set(kAXMinimizedAttribute, kCFBooleanFalse) }

    /// The one its program works in. False: just now it wants none or another one.
    func becomeMain() -> Bool { bool(kAXMainAttribute) || set(kAXMainAttribute, kCFBooleanTrue) && bool(kAXMainAttribute) }

    /// Before all others of its program, and the one the program works in.
    func raise() {
        _ = becomeMain()
        AXUIElementPerformAction(element, kAXRaiseAction as CFString)
    }

    func goFullScreen() { set("AXFullScreen", kCFBooleanTrue) }

    /// False: the window does not listen. On its way to full screen it does not either, so it is asked again.
    func leaveFullScreen() -> Bool {
        for _ in 0..<3 {
            guard set("AXFullScreen", kCFBooleanFalse) else { return false }
            for _ in 0..<20 where isFullScreen { usleep(50_000) }
            if !isFullScreen { return true }
        }
        return false
    }

    // MARK: What is under a point

    /// A piece of a window, like the field with an address. The same piece is known again.
    struct Piece: Equatable, @unchecked Sendable {
        fileprivate let element: AXUIElement

        /// Buttons, fields and tabs. A page or a film is none of these.
        var isTool: Bool {
            var role: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role) == .success, let role = role as? String else { return false }
            return [kAXTextFieldRole, kAXButtonRole, kAXToolbarRole, kAXTabGroupRole, kAXRadioButtonRole, kAXPopUpButtonRole, kAXMenuButtonRole, kAXComboBoxRole].contains(role)
        }
    }

    static func piece(of pid: pid_t, at place: CGPoint) -> Piece? {
        var element: AXUIElement?
        return AXUIElementCopyElementAtPosition(program(pid), Float(place.x), Float(place.y), &element) == .success ? element.map(Piece.init) : nil
    }

    // MARK: All windows

    private static func program(_ pid: pid_t) -> AXUIElement {
        let program = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(program, 1.5)
        return program
    }

    /// The window a program is working in, on whatever desktop it is.
    static func main(_ pid: pid_t) -> [AXWindow] {
        let program = program(pid)
        return [kAXMainWindowAttribute, kAXFocusedWindowAttribute].compactMap { name in
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(program, name as CFString, &value) == .success, let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
            return AXWindow(element: value as! AXUIElement, pid: pid)
        }
    }

    /// A window of a program in full screen. The list of the windows names only those on the desktop in front, but the main window
    /// is known wherever it is. "only": one of these.
    static func fullScreen(_ pid: pid_t, only ids: Set<CGWindowID>? = nil) -> AXWindow? {
        (main(pid) + (all(pid) ?? [])).first { window in window.isFullScreen && (ids == nil || window.id.map { ids?.contains($0) == true } != false) }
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
