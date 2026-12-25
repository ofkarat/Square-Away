// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

/// A file or a folder a program has left on the Mac.
struct Trace: Identifiable, Equatable, Sendable {
    enum Kind: Int, CaseIterable, Sendable { case program, settings, data, cache, background, logs }

    let url: URL
    let kind: Kind
    /// Nil: macOS does not let me look inside.
    var size: Int64?
    /// Other programs on this Mac that use it too.
    var users: [String] = []
    /// macOS lets only the user take it away, by hand in Finder.
    var isGuarded = false
    /// The name only looks like the name of the program: the user decides.
    var isGuess = false
    var id: String { url.path }

    /// What is chosen from the beginning: everything that belongs to this program alone.
    var isSure: Bool { users.isEmpty && !isGuarded && !isGuess }
}
