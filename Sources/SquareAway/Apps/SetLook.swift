// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

/// The color of a set. The first one goes with the theme.
enum SetTint: String, Codable, CaseIterable { case theme, red, orange, yellow, green, teal, blue, purple, pink, gray }

/// How a set looks in the window and in the menu bar.
struct SetLook: Codable, Equatable {
    /// The name of a sign of macOS.
    var symbol = "square.stack.3d.up"
    var tint = SetTint.theme
    var hasFrame = false
    var hasFill = false

    /// Signs that have been in macOS since version 14 at the latest.
    static let symbols = [
        "square.stack.3d.up", "briefcase", "desktopcomputer", "laptopcomputer", "terminal", "hammer", "wrench.and.screwdriver", "chart.bar",
        "chart.line.uptrend.xyaxis", "dollarsign.circle", "creditcard", "cart", "envelope", "message", "phone", "video",
        "person.2", "globe", "newspaper", "book", "graduationcap", "pencil", "paintbrush", "camera",
        "photo", "film", "play.tv", "music.note", "headphones", "mic", "gamecontroller", "puzzlepiece",
        "heart", "star", "bolt", "flame", "leaf", "sun.max", "moon.stars", "bed.double",
        "house", "cup.and.saucer", "fork.knife", "dumbbell", "figure.run", "bicycle", "car", "airplane",
    ]
}
