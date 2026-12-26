// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

/// A part of the panel in the menu bar. The open programs stand below the sets: they need more room as soon as a set is opened, and what was pressed must stay in its place.
enum PanelBlock: String, Codable, CaseIterable {
    case hiding, swap, sets, open, windows, displays, layouts, folders, closing, next
}

/// What the panel consists of: the blocks in their order, which of them are shown, and how it looks.
struct PanelLayout: Codable, Equatable {
    /// How much of a set is to be seen.
    enum SetStyle: String, Codable, CaseIterable { case icon, name, full }

    enum Scheme: CaseIterable {
        case quick, usual, full

        var blocks: [PanelBlock] {
            switch self {
            case .quick: return [.hiding, .sets]
            case .usual: return [.hiding, .sets, .windows, .displays, .closing, .next]
            case .full: return PanelBlock.allCases
            }
        }
    }

    private(set) var order = PanelBlock.allCases
    private(set) var on = Set(Scheme.usual.blocks)
    /// The layouts to press in the block with the windows.
    var tiles: [WindowLayout] = [.center, .fill, .leftRight, .columns, .grid]
    var setStyle = SetStyle.full
    /// The frame and the background in the color of the set, for all sets at once. A set may have them by itself too.
    var framesSets = false
    var fillsSets = false
    /// The name of the app with "Open Window" and "Settings".
    var hasHeader = true
    /// Nil: the theme of the window.
    var theme: String?

    static let mostTiles = 10
    /// The usual order up to version 3.1.
    private static let before: [PanelBlock] = [.hiding, .swap, .open, .sets, .windows, .layouts, .folders, .closing, .next]

    /// The blocks to show, from top to bottom.
    var shown: [PanelBlock] { order.filter(on.contains) }

    /// The ready-made scheme this layout is equal to; the look does not matter.
    var scheme: Scheme? { order == PanelBlock.allCases ? Scheme.allCases.first { Set($0.blocks) == on } : nil }

    // MARK: Changes

    mutating func choose(_ scheme: Scheme) {
        order = PanelBlock.allCases
        on = Set(scheme.blocks)
    }

    /// An empty panel would be of no use: the last block stays.
    func canTurnOff(_ block: PanelBlock) -> Bool { on != [block] }

    mutating func set(_ block: PanelBlock, _ isOn: Bool) {
        if isOn { on.insert(block) } else if canTurnOff(block) { on.remove(block) }
    }

    mutating func move(from: Int, to: Int) {
        guard order.indices.contains(from), order.indices.contains(to) else { return }
        order.insert(order.remove(at: from), at: to)
    }

    /// One tile at least, and no more than fit; they keep the order of the page with the windows.
    mutating func set(_ tile: WindowLayout, _ isOn: Bool) {
        var chosen = Set(tiles)
        if isOn { if chosen.count < Self.mostTiles { chosen.insert(tile) } } else if chosen.count > 1 { chosen.remove(tile) }
        tiles = WindowLayout.allCases.filter(chosen.contains)
    }

    // MARK: Saved

    init() {}

    /// Blocks this version does not know are left out, new ones come last.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, _ standard: T) -> T { (try? values.decodeIfPresent(T.self, forKey: key)) ?? standard }
        var seen: Set<PanelBlock> = []
        let known = read(.order, [String]()).compactMap(PanelBlock.init).filter { seen.insert($0).inserted }
        order = known == Self.before ? PanelBlock.allCases : known + PanelBlock.allCases.filter { !known.contains($0) }
        var kept = Set(read(.on, [String]()).compactMap(PanelBlock.init))
        // Up to version 3.3 there was no block for the displays. It is to be seen only while there are several, so it joins the one for the windows.
        if !known.contains(.displays), let windows = order.firstIndex(of: .windows), known.contains(.windows) {
            order.removeAll { $0 == .displays }
            order.insert(.displays, at: windows + 1)
            if kept.contains(.windows) { kept.insert(.displays) }
        }
        if !kept.isEmpty { on = kept }
        let layouts = read(.tiles, [String]()).compactMap(WindowLayout.init)
        if !layouts.isEmpty { tiles = Array(layouts.prefix(Self.mostTiles)) }
        setStyle = read(.setStyle, .full)
        framesSets = read(.framesSets, false)
        fillsSets = read(.fillsSets, false)
        hasHeader = read(.hasHeader, true)
        theme = read(.theme, String?.none)
    }
}
