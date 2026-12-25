// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation
import Security

/// By what the files of a program are recognized: its identifiers, its names and the groups it shares with other programs.
struct AppTraits: Sendable {
    let url: URL
    /// The main identifier, "com.colliderli.iina".
    let id: String
    let name: String
    /// The identifiers of the program and of its parts: extensions, helpers and services.
    var ids: Set<String>
    /// Small letters.
    let names: Set<String>
    /// The same without anything between the words: "dolphin_anty" is "Dolphin Anty".
    private let joined: Set<String>
    /// The company in the identifier: many keep their programs in one folder with this name.
    var vendor: String?
    var groups: Set<String> = []

    init?(_ url: URL) {
        guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier, !id.isEmpty else { return nil }
        self.init(url: url, id: id, name: Self.shown(url), parts: Self.parts(of: url), words: ["CFBundleName", "CFBundleDisplayName", "CFBundleExecutable"].compactMap { bundle.infoDictionary?[$0] as? String } + ElectronApp.names(url))
        groups = Self.groups(of: url)
    }

    init(url: URL, id: String, name: String, parts: [String] = [], words: [String] = [], groups: Set<String> = []) {
        self.url = url
        self.id = id
        self.name = name
        self.groups = groups
        ids = Set([id] + parts.filter { Self.isOwn($0, of: id) })
        let file = url.deletingPathExtension().lastPathComponent
        names = Set(([file, name] + words).map { $0.trimmingCharacters(in: .whitespaces).lowercased() }).filter { Self.isTelling($0) }
        joined = Set(names.map(Self.join).filter { $0.count >= 5 && Self.isTelling($0) })
        let company = id.split(separator: ".").map { $0.lowercased() }
        vendor = company.count >= 3 ? company[1] : nil
    }

    /// The name of a program as Finder shows it.
    static func shown(_ url: URL) -> String {
        let name = FileManager.default.displayName(atPath: url.path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }

    // MARK: Which names tell something

    /// Names a folder of anybody could have.
    private static let common: Set<String> = [
        "app", "apps", "apple", "application", "applications", "assistant", "audio", "backup", "backups", "books", "browser", "cache", "caches", "calculator", "calendar", "calendars", "chat", "client", "clock", "com",
        "common", "contacts", "containers", "cookies", "crashreporter", "data", "desktop", "developer", "dictionary", "dock", "documents", "downloads", "electron", "extensions", "favorites", "finder", "fonts", "framework",
        "frameworks", "game", "games", "github", "google", "helper", "home", "icloud", "icons", "images", "installer", "io", "java", "keychains", "launcher", "library", "local", "login", "logs", "mac", "macos", "mail", "maps",
        "media", "messages", "metadata", "microsoft", "mobile documents", "movies", "music", "net", "network", "news", "notes", "org", "photos", "player", "plugins", "podcasts", "preferences", "printers", "python", "receipts",
        "reminders", "safari", "saved application state", "screen savers", "screensavers", "scripts", "services", "settings", "setup", "shared", "sounds", "speech", "spelling", "stickers", "stocks", "store", "support", "sync",
        "system", "temp", "terminal", "themes", "tools", "translation", "tv", "updater", "updates", "user", "users", "utilities", "video", "weather", "web", "webkit", "widgets",
    ]

    static func isTelling(_ name: String) -> Bool { name.count >= 3 && !common.contains(name) }

    private static func join(_ name: String) -> String { String(name.lowercased().filter { !" _-.".contains($0) }) }

    /// Parts made by others are in many programs at once, for example the one that installs updates.
    static func isOwn(_ part: String, of id: String) -> Bool {
        let part = part.lowercased(), id = id.lowercased()
        guard part.split(separator: ".").count >= 2, !part.hasPrefix("org.sparkle-project."), !part.contains(".sparkle") else { return false }
        if part.hasPrefix("com.apple."), !id.hasPrefix("com.apple.") { return false }
        // The same company, or a part that begins like the program itself.
        return part.hasPrefix(id + ".") || part.split(separator: ".").prefix(2) == id.split(separator: ".").prefix(2)
    }

    // MARK: Parts

    private static func parts(of app: URL) -> [String] {
        let contents = app.appendingPathComponent("Contents"), fm = FileManager.default
        var found: [String] = []
        for folder in ["PlugIns", "Extensions", "XPCServices", "Helpers", "Library/LoginItems", "Library/SystemExtensions", "Library/LaunchServices", "Frameworks", "MacOS"] {
            for item in (try? fm.contentsOfDirectory(at: contents.appendingPathComponent(folder), includingPropertiesForKeys: nil)) ?? [] where ["appex", "app", "xpc", "systemextension"].contains(item.pathExtension) {
                if let id = Bundle(url: item)?.bundleIdentifier { found.append(id) }
            }
        }
        for folder in ["Library/LaunchAgents", "Library/LaunchDaemons"] {
            for item in (try? fm.contentsOfDirectory(at: contents.appendingPathComponent(folder), includingPropertiesForKeys: nil)) ?? [] where item.pathExtension == "plist" {
                if let label = NSDictionary(contentsOf: item)?["Label"] as? String { found.append(label) }
            }
        }
        // Helpers that macOS starts with more rights are single files named by their identifier.
        for item in (try? fm.contentsOfDirectory(atPath: contents.appendingPathComponent("Library/LaunchServices").path)) ?? [] where item.split(separator: ".").count >= 3 { found.append(item) }
        return found
    }

    /// The common folders named in the signature of the program and of its extensions.
    private static func groups(of app: URL) -> Set<String> {
        let plugins = (try? FileManager.default.contentsOfDirectory(at: app.appendingPathComponent("Contents/PlugIns"), includingPropertiesForKeys: nil)) ?? []
        return Set(([app] + plugins.filter { $0.pathExtension == "appex" }).flatMap { place -> [String] in
            var code: SecStaticCode?, info: CFDictionary?
            guard SecStaticCodeCreateWithPath(place as CFURL, [], &code) == errSecSuccess, let code,
                  SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSRequirementInformation), &info) == errSecSuccess,
                  let rights = (info as? [String: Any])?[kSecCodeInfoEntitlementsDict as String] as? [String: Any] else { return [] }
            return rights["com.apple.security.application-groups"] as? [String] ?? []
        })
    }

    // MARK: Matching

    /// The identifier a file name begins with, if it is one of these: "com.colliderli.iina.plist", "com.colliderli.iina.savedState".
    static func longest(_ name: String, among ids: Set<String>) -> String? {
        let name = name.lowercased()
        return ids.filter { id in
            let id = id.lowercased()
            return name == id || name.hasPrefix(id + ".") || name.hasPrefix(id + "-")
        }.max { $0.count < $1.count }
    }

    /// "others": the identifiers of all other programs. "com.google.Chrome.canary" is not a part of "com.google.Chrome".
    func owns(file: String, others: Set<String>) -> Bool {
        guard let own = Self.longest(file, among: ids) else { return false }
        guard let foreign = Self.longest(file, among: others) else { return true }
        return own.count >= foreign.count
    }

    /// The name alone: "IINA", never "IINA and friends".
    func isNamed(_ file: String) -> Bool { names.contains(file.lowercased()) || joined.contains(Self.join(file)) }

    /// Perhaps a file of this program, but only the user can tell: "Telegram Updates" of "Telegram", "Anty" of "com.ru.dolphin.anty".
    func resembles(_ file: String) -> Bool {
        let file = file.lowercased()
        if let last = id.split(separator: ".").last.map({ $0.lowercased() }), Self.isTelling(last), file == last { return true }
        return names.contains { $0.count >= 5 && file.hasPrefix($0 + " ") }
    }
}
