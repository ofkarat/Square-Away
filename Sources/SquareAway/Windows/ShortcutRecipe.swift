// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

/// Writes the shortcut itself: the same actions a person would put together in the app Shortcuts by hand.
///
/// It gets a text like {"do": [{"n": 2, "at": "0|33|800|600", "what": "move", "x": 356, "y": 80, "w": 0, "h": 0}]}, does one step after
/// another and answers with its name and version and a line "x|y|width|height" for every window.
struct ShortcutRecipe {
    private typealias Part = [String: Any]

    private var actions: [Part] = []
    private var count = 0

    static func windows() throws -> Data {
        var recipe = ShortcutRecipe()
        recipe.write()
        return try PropertyListSerialization.data(fromPropertyList: [
            "WFWorkflowActions": recipe.actions,
            "WFWorkflowClientVersion": "2700.0.0", "WFWorkflowMinimumClientVersion": 900, "WFWorkflowMinimumClientVersionString": "900",
            // Four squares on blue.
            "WFWorkflowIcon": ["WFWorkflowIconStartColor": 463_140_863, "WFWorkflowIconGlyphNumber": 59_739],
            "WFWorkflowImportQuestions": [Any](), "WFWorkflowTypes": [Any](), "WFWorkflowHasShortcutInputVariables": true, "WFWorkflowHasOutputFallback": false,
            "WFWorkflowInputContentItemClasses": ["WFStringContentItem", "WFGenericFileContentItem"], "WFWorkflowOutputContentItemClasses": ["WFStringContentItem"],
        ] as Part, format: .binary, options: 0)
    }

    // MARK: The actions

    private mutating func write() {
        let item: Part = ["Type": "Variable", "VariableName": "Repeat Item"]
        let request = add("detect.dictionary", "Request", ["WFInput": Self.token(["Type": "ExtensionInput"])])

        let step = begin("repeat.each", ["WFInput": Self.token(value("do", of: request))])
        let place = number("n", of: item), seen = text(value("at", of: item)), what = text(value("what", of: item))
        // The order may have changed since: every step looks anew. What has been found is good for one step only.
        let window = add("getitemfromlist", "Window", ["WFInput": Self.token(windows()), "WFItemSpecifier": "Item At Index", "WFItemIndex": Self.token(place)])
        let isSame = when(frame(of: window), is: Self.text("\u{FFFC}", [seen]))
        let isMove = when(what, is: "move")
        let x = number("x", of: item), y = number("y", of: item)
        add("movewindow", "Moved", ["WFWindow": Self.token(window), "WFPosition": "Coordinates", "WFXCoordinate": Self.token(x), "WFYCoordinate": Self.token(y), "WFBringToFront": false])
        mark("conditional", isMove, 1)
        let width = number("w", of: item), height = number("h", of: item)
        add("resizewindow", "Resized", ["WFWindow": Self.token(window), "WFConfiguration": "Dimensions", "WFWidth": Self.token(width), "WFHeight": Self.token(height), "WFBringToFront": false])
        mark("conditional", isMove, 2)
        mark("conditional", isSame, 2)
        mark("repeat.each", step, 2)

        let every = begin("repeat.each", ["WFInput": Self.token(windows())])
        _ = frame(of: item)
        let frames = add("repeat.each", "Frames", ["GroupingIdentifier": every, "WFControlFlowMode": 2])
        let lines = add("text.combine", "Lines", ["text": Self.token(frames), "WFTextSeparator": "New Lines"])
        add("output", "Answer", ["WFOutput": Self.text("\(WindowShortcut.name) \(WindowShortcut.version)\n\u{FFFC}", [lines])])
    }

    // MARK: Words

    private mutating func id() -> String {
        count += 1
        return String(format: "5351A0A7-2026-4C23-8000-%012X", count)
    }

    /// Adds an action. The answer stands for its result further on.
    @discardableResult
    private mutating func add(_ kind: String, _ name: String, _ parameters: Part) -> Part {
        let id = id()
        actions.append(["WFWorkflowActionIdentifier": "is.workflow.actions." + kind, "WFWorkflowActionParameters": parameters.merging(["UUID": id, "CustomOutputName": name]) { one, _ in one }])
        return ["Type": "ActionOutput", "OutputUUID": id, "OutputName": name]
    }

    private mutating func begin(_ kind: String, _ parameters: Part) -> String {
        let group = id()
        mark(kind, group, 0, parameters)
        return group
    }

    /// The beginning, the middle or the end of a block.
    private mutating func mark(_ kind: String, _ group: String, _ mode: Int, _ parameters: Part = [:]) {
        actions.append(["WFWorkflowActionIdentifier": "is.workflow.actions." + kind, "WFWorkflowActionParameters": parameters.merging(["GroupingIdentifier": group, "WFControlFlowMode": mode]) { one, _ in one }])
    }

    private mutating func when(_ left: Part, is right: Any) -> String {
        begin("conditional", ["WFInput": ["Type": "Variable", "Variable": Self.token(left)] as Part, "WFCondition": 4, "WFConditionalActionString": right])
    }

    private mutating func value(_ key: String, of source: Part) -> Part {
        add("getvalueforkey", "Value " + key, ["WFInput": Self.token(source), "WFDictionaryKey": key, "WFGetDictionaryValueType": "Value"])
    }

    /// The actions for windows take only real numbers, and a comparison only a real text.
    private mutating func number(_ key: String, of source: Part) -> Part { let value = value(key, of: source); return add("number", "Number " + key, ["WFNumberActionNumber": Self.token(value)]) }
    private mutating func text(_ value: Part) -> Part { add("gettext", "Text", ["WFTextActionText": Self.text("\u{FFFC}", [value])]) }

    private mutating func windows() -> Part {
        add("filter.windows", "Windows", ["WFContentItemInputParameter": "Library", "WFContentItemLimitEnabled": false, "WFContentItemLimitNumber": 1.0])
    }

    private mutating func frame(of window: Part) -> Part {
        let sides = ["X Position", "Y Position", "Width", "Height"].map { side in
            window.merging(["Aggrandizements": [["Type": "WFPropertyVariableAggrandizement", "PropertyName": side]]]) { one, _ in one }
        }
        return add("gettext", "Frame", ["WFTextActionText": Self.text("\u{FFFC}|\u{FFFC}|\u{FFFC}|\u{FFFC}", sides)])
    }

    private static func token(_ value: Part) -> Part { ["Value": value, "WFSerializationType": "WFTextTokenAttachment"] }

    /// A text with values where the marks are.
    private static func text(_ string: String, _ values: [Part]) -> Part {
        let places = string.utf16.enumerated().filter { $0.element == 0xFFFC }.map(\.offset)
        let attached = Dictionary(uniqueKeysWithValues: zip(places.map { "{\($0), 1}" }, values))
        return ["Value": ["string": string, "attachmentsByRange": attached] as Part, "WFSerializationType": "WFTextTokenString"]
    }
}
