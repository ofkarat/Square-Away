// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit

/// Asks another program for something the way scripts do. macOS asks the user about every such program once.
/// The calls wait for that program: never on the main thread.
struct ScriptedApp {
    enum Permission { case given, unknown, denied, closed }

    /// A program that answers no or does not understand the question.
    struct Refusal: Error { let code: Int }

    let id: String
    private var address: NSAppleEventDescriptor { NSAppleEventDescriptor(bundleIdentifier: id) }

    // MARK: Permission

    /// "asks": macOS shows its question, and the call waits until the user has answered it.
    func permission(asks: Bool) -> Permission {
        guard let target = address.aeDesc else { return .denied }
        switch Int(AEDeterminePermissionToAutomateTarget(target, typeWildCard, typeWildCard, asks)) {
        case 0: return .given
        case -1744: return .unknown // errAEEventWouldRequireUserConsent
        case Int(procNotFound): return .closed
        default: return .denied
        }
    }

    // MARK: Events

    @discardableResult
    func send(_ event: String, _ object: NSAppleEventDescriptor, to value: NSAppleEventDescriptor? = nil, kind: String? = nil, patience: TimeInterval = 3) throws -> NSAppleEventDescriptor? {
        let message = NSAppleEventDescriptor(eventClass: Code.core, eventID: event.code, targetDescriptor: address, returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        message.setParam(object, forKeyword: Code.direct)
        if let value { message.setParam(value, forKeyword: Code.data) }
        if let kind { message.setParam(NSAppleEventDescriptor(typeCode: kind.code), forKeyword: "kocl".code) }
        let reply = try message.sendEvent(options: [.waitForReply, .canInteract, .dontRecord], timeout: patience)
        if let code = reply.paramDescriptor(forKeyword: "errn".code)?.int32Value, code != 0 { throw Refusal(code: Int(code)) }
        return reply.paramDescriptor(forKeyword: Code.direct)
    }

    func get(_ object: NSAppleEventDescriptor) throws -> NSAppleEventDescriptor? { try send("getd", object) }
    /// How many objects of a kind the program has.
    func count(_ kind: String) throws -> NSAppleEventDescriptor? { try send("cnte", .null(), kind: kind) }
    func set(_ object: NSAppleEventDescriptor, to value: NSAppleEventDescriptor) throws { try send("setd", object, to: value) }

    // MARK: Objects

    /// "every window", "window id 12", "window 3".
    static func object(_ kind: String, form: String, _ key: NSAppleEventDescriptor, of container: NSAppleEventDescriptor = .null()) -> NSAppleEventDescriptor {
        let record = NSAppleEventDescriptor.record()
        record.setDescriptor(NSAppleEventDescriptor(typeCode: kind.code), forKeyword: "want".code)
        record.setDescriptor(NSAppleEventDescriptor(enumCode: form.code), forKeyword: "form".code)
        record.setDescriptor(key, forKeyword: "seld".code)
        record.setDescriptor(container, forKeyword: "from".code)
        return record.coerce(toDescriptorType: "obj ".code) ?? record
    }

    static func every(_ kind: String, of container: NSAppleEventDescriptor = .null()) -> NSAppleEventDescriptor {
        var all = "all ".code
        return object(kind, form: "indx", NSAppleEventDescriptor(descriptorType: "abso".code, bytes: &all, length: 4) ?? .null(), of: container)
    }

    static func property(_ name: String, of object: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        self.object("prop", form: "prop", NSAppleEventDescriptor(typeCode: name.code), of: object)
    }

    private enum Code {
        static let core = "core".code, direct = "----".code, data = "data".code
    }
}

extension String {
    /// Four letters, as the events name everything.
    var code: FourCharCode { utf8.reduce(0) { $0 << 8 | FourCharCode($1) } }
}

extension NSAppleEventDescriptor {
    /// The parts of a list; a single value is a list of one.
    var parts: [NSAppleEventDescriptor] {
        guard descriptorType == "list".code else { return [self] }
        return numberOfItems > 0 ? (1...numberOfItems).compactMap { atIndex($0) } : []
    }
}
