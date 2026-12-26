// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import SwiftUI

/// Every size of the windows, the sheets, the rows and the buttons. The views take them from here,
/// so that what is alike has the same size everywhere.
enum Metrics {
    // MARK: The window

    static let window = CGSize(width: 880, height: 700), smallest = CGSize(width: 684, height: 400)
    /// The title of the page and the three buttons of the window.
    static let header: CGFloat = 52
    /// However wide the window is, a column is not wider than this.
    static let column: CGFloat = 760
    /// A page begins right under the header; the ring around its first control reaches a little over it.
    static let pageTop: CGFloat = 6, pageBottom: CGFloat = 24

    static let menuTop: CGFloat = 2

    /// What depends on the size of the window.
    struct Room: Equatable {
        var menu: CGFloat = 192, margin: CGFloat = 24
        var item: CGFloat = 34, itemGap: CGFloat = 3, divide: CGFloat = 8, foot: CGFloat = 12

        init(_ size: CGSize = window) {
            if size.width < 800 { (menu, margin) = (168, 20) }
            if size.height < 480 { (item, itemGap, divide, foot) = (28, 1, 4, 8) }
        }

        /// What the menu leaves for its words beside the signs.
        var word: CGFloat { menu - 62 }
        /// Where its last line ends.
        var menuEnd: CGFloat {
            let lines = CGFloat(Page.allCases.count)
            return header + menuTop + lines * item + (lines - 2) * itemGap + 2 * divide + 1
        }

        func column(in width: CGFloat) -> CGFloat { max(0, min(Metrics.column, width - 2 * margin)) }
    }

    // MARK: Cards and rows

    static let part: CGFloat = 16, heading: CGFloat = 7
    static let cardCorner: CGFloat = 16, cardMargin: CGFloat = 13, rowMargin: CGFloat = 14
    static let row: CGFloat = 48, noteRow: CGFloat = 52, rowGap: CGFloat = 12
    /// A block of the panel in the list where their order is changed.
    static let block: CGFloat = 44
    /// A list, the field of a key or a button at the end of a row.
    static let field = CGSize(width: 190, height: 30), fieldCorner: CGFloat = 8
    /// A button that is only a sign, and the room before it.
    static let sign: CGFloat = 28, signGap: CGFloat = 6
    static let toggle = CGSize(width: 38, height: 22)
    static let tile: CGFloat = 30, icon: CGFloat = 28
    /// The handle of a row that can be dragged.
    static let handle = CGSize(width: 22, height: 28)
    /// A check mark or a small sign before a text, the dot of something new, a line that shows how far something is.
    static let mark: CGFloat = 18, dot: CGFloat = 8, progress: CGFloat = 6
    /// As large as in the title bar.
    static let redButton: CGFloat = 14
    /// A page, a file or a key on a small label.
    static let label: CGFloat = 24, labelText: CGFloat = 220, labelSign: CGFloat = 15
    static let slider: CGFloat = 24, sliderKnob: CGFloat = 20, sliderLine: CGFloat = 5, sliderName: CGFloat = 76, sliderValue: CGFloat = 48

    // MARK: Pictures

    /// A program to choose, and the pictures of a pair.
    static let program: CGFloat = 88, programIcon: CGFloat = 46, programName: CGFloat = 29, programGap: CGFloat = 4
    static let pairIcon: CGFloat = 56, pairSign: CGFloat = 44, pairName: CGFloat = 136
    /// The icon of Square Away: on its page, among the others, on a sheet, in the panel.
    static let aboutIcon: CGFloat = 76, choiceIcon: CGFloat = 54, sheetIcon: CGFloat = 40, panelIcon: CGFloat = 20
    /// The icon in the Dock. On a Retina display these are the 512 dots of its picture: a larger one costs memory and shows nothing more.
    static let dockIcon: CGFloat = 256
    /// The sign of a set and its programs: in its card, in the panel, in the panel next to another one, and alone.
    static let badge: CGFloat = 38, setIcon: CGFloat = 32, panelBadge: CGFloat = 32, nameBadge: CGFloat = 26, bareBadge: CGFloat = 34
    /// The signs to choose for a set, and the circles with its colors.
    static let symbol: CGFloat = 36, tint: CGFloat = 24, tintPlace: CGFloat = 34
    /// A display with the programs on it.
    static let board: CGFloat = 196, boardTile: CGFloat = 70, boardIcon: CGFloat = 38, boardName: CGFloat = 28
    /// The displays in small, and a layout: on the page, on a sheet, as a button without a name.
    static let scene: CGFloat = 176, layout: CGFloat = 40, sheetLayout: CGFloat = 36, smallLayout: CGFloat = 32, layoutsInRow = 5
    /// What quick switch does: the keys, and what goes and comes.
    static let swapKeys = CGSize(width: 52, height: 46), swapStage = CGSize(width: 78, height: 56)
    static let theme: CGFloat = 64, guide = CGSize(width: 160, height: 84), code: CGFloat = 180

    // MARK: Pages with a text in the middle

    static let words: CGFloat = 440, bigSign: CGFloat = 72, emptySign: CGFloat = 60, link: CGFloat = 40
    /// An app to uninstall in the list, a list with nothing in it, and the wait.
    static let removalRow: CGFloat = 50, removalIcon: CGFloat = 34, nothing: CGFloat = 120, wait: CGFloat = 320

    // MARK: Buttons side by side

    static let gap: CGFloat = 8
    static let button: CGFloat = 30, segments: CGFloat = 38, segmentsMargin: CGFloat = 4
    /// What a button needs besides its words: for its edges, for a sign, and for air where the words set its width.
    static let buttonEdges: CGFloat = 12, buttonSign: CGFloat = 22, buttonAir: CGFloat = 16
    /// Two or more choices within a row.
    static let rowSegments: CGFloat = 220, wideSegments: CGFloat = 300
    static let input: CGFloat = 34, time: CGFloat = 104
    /// Next to the address of a page, and "all" and "none" next to the search for a program.
    static let browser: CGFloat = 170, add: CGFloat = 110, choice: CGFloat = 116

    /// The bar at the lower edge of a page.
    static let bar: CGFloat = 40, barColumns = 3, barTop: CGFloat = 12, barBottom: CGFloat = 14
    static let barHeight = barTop + bar + barBottom
    /// A report over the bar.
    static let notice: CGFloat = 520, noticeGap: CGFloat = 10

    // MARK: Sheets

    static let editor: CGFloat = 640, message: CGFloat = 420, sheetMargin: CGFloat = 22
    static let sheetButton = CGSize(width: 130, height: 32)
    /// One of the three steps of a rule, the panel with the choices next to them and the words on them, and how the rule will look.
    static let step = CGSize(width: 184, height: 92), stepTitle: CGFloat = 121, sample: CGFloat = 54
    static let steps = 3 * step.height + 2 * gap, stepText: CGFloat = 48, stepTile: CGFloat = 35, stepWord: CGFloat = 138, stepRow: CGFloat = 61
    /// What is under the tabs of a set, and the programs under other choices.
    static let tabHeight: CGFloat = 316, programs: CGFloat = 210
    /// Long texts and lists, the license under its summary, what is new in a version that can be downloaded.
    static let texts: CGFloat = 330, license: CGFloat = 230, news: CGFloat = 200
    static let network: CGFloat = 46

    // MARK: The menu bar and the corner of the screen

    static let panel: CGFloat = 316, panelMargin: CGFloat = 12, panelCorner: CGFloat = 20, blockCorner: CGFloat = 14
    static let panelButton: CGFloat = 28, panelPair: CGFloat = 66, panelWide: CGFloat = 34, panelTile: CGFloat = 66, panelSign: CGFloat = 22, panelProgram: CGFloat = 32
    static let plate: CGFloat = 320, plateEdge: CGFloat = 20, plateGap: CGFloat = 10

    /// The picture on the page about the menu bar: its share of the column.
    static func picture(in column: CGFloat) -> CGFloat { min(max((column * 0.4).rounded(), 184), 280) }
}

private struct RoomKey: EnvironmentKey { static let defaultValue = Metrics.Room() }

extension EnvironmentValues {
    var room: Metrics.Room {
        get { self[RoomKey.self] }
        set { self[RoomKey.self] = newValue }
    }
}

/// How much room a text needs, so that buttons side by side get one width and one size of letters.
enum Fit {
    static func width(_ text: String, _ size: CGFloat = 13, _ weight: NSFont.Weight = .semibold) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: weight)]).width)
    }

    /// By how much the letters of all these texts have to be smaller for the longest of them to fit.
    static func scale(_ widths: [CGFloat], in room: CGFloat) -> CGFloat {
        guard let longest = widths.max(), longest > room, room > 0 else { return 1 }
        return max(0.6, room / longest)
    }
}
