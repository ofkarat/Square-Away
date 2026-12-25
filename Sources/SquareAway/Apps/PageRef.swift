// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

/// A page on the web, and the browser it belongs to.
struct PageRef: Codable, Equatable, Identifiable {
    var id = UUID()
    var address: String
    /// Nil: whatever browser macOS uses.
    var browser: String?

    /// People write "youtube.com".
    static func url(_ address: String) -> URL? {
        let text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(where: \.isWhitespace), let url = URL(string: text.contains("://") ? text : "https://" + text),
              ["http", "https"].contains(url.scheme?.lowercased() ?? ""), let host = url.host(percentEncoded: false),
              host == "localhost" || (host.contains(".") && !host.hasPrefix(".") && !host.hasSuffix(".")) else { return nil }
        return url
    }

    var url: URL? { Self.url(address) }

    /// "youtube.com/feed".
    var title: String {
        guard let url else { return address }
        let path = url.path(percentEncoded: false)
        return Self.host(url) + (path == "/" ? "" : path)
    }

    private static func host(_ url: URL) -> String {
        let host = (url.host(percentEncoded: false) ?? "").lowercased()
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// Whether an open tab is this page: the same site, and the same place in it or one below.
    /// "youtube.com" means everything there, "youtube.com/feed" only that part.
    func isShown(at tab: String) -> Bool {
        guard let mine = url, let other = URL(string: tab), Self.host(mine) == Self.host(other), mine.port == other.port else { return false }
        func parts(_ url: URL) -> [String] { url.path(percentEncoded: false).split(separator: "/").map(String.init) }
        guard parts(other).starts(with: parts(mine)) else { return false }
        // A certain video is named after the question mark.
        guard let query = mine.query(percentEncoded: false), !query.isEmpty else { return true }
        let there = Set((other.query(percentEncoded: false) ?? "").split(separator: "&"))
        return query.split(separator: "&").allSatisfy(there.contains)
    }
}
