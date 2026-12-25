// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

/// How Finder groups the contents of a folder. The raw values are Finder's own.
enum FolderGroup: String, Codable, CaseIterable {
    case none = "None", kind = "Kind", name = "Name", application = "Application", lastOpened = "Date Last Opened", added = "Date Added"
    case modified = "Date Modified", created = "Date Created", size = "Size", tags = "Finder Tags"
}

/// How the items are sorted, inside the groups too. The raw values are Finder's own.
enum FolderSort: String, Codable, CaseIterable {
    case name, kind, lastOpened = "dateLastOpened", added = "dateAdded", modified = "dateModified", created = "dateCreated", size, tags = "label"

    /// The same in the settings of Finder.
    var preference: String {
        switch self {
        case .name: return "Name"
        case .kind: return "Kind"
        case .lastOpened: return "Date Last Opened"
        case .added: return "Date Added"
        case .modified: return "Date Modified"
        case .created: return "Date Created"
        case .size: return "Size"
        case .tags: return "Finder Tags"
        }
    }
}

struct FolderView: Codable, Equatable {
    var group = FolderGroup.kind
    var sort = FolderSort.name
}

/// A folder with a view of its own.
struct FolderRule: Codable, Equatable, Identifiable {
    var path: String
    var view: FolderView
    var id: String { path }
}

extension DSStore {
    /// Gives the named folders the view, or takes their groups away; false when nothing changes. A folder's view is kept in the file of its parent.
    mutating func setView(_ view: FolderView?, for names: [String]) -> Bool {
        let wanted = Set(names)
        guard let view else {
            let before = records.count
            records.removeAll { wanted.contains($0.name) && $0.code == "GRP0" }
            return records.count < before
        }
        var grouped: Set<String> = [], marked: Set<String> = [], isChanged = false
        for index in records.indices where wanted.contains(records[index].name) {
            switch records[index].code {
            case "GRP0":
                grouped.insert(records[index].name)
                if records[index].value != .text(view.group.rawValue) {
                    records[index].value = .text(view.group.rawValue)
                    isChanged = true
                }
            case "vSrn": marked.insert(records[index].name)
            case "icvp": isChanged = Self.sort(&records[index], "arrangeBy", view.sort) || isChanged
            case "lsvp", "lsvP", "lsvC": isChanged = Self.sort(&records[index], "sortColumn", view.sort) || isChanged
            default: break
            }
        }
        for name in names {
            if !grouped.contains(name) { records.append(Record(name: name, code: "GRP0", value: .text(view.group.rawValue))) }
            if !marked.contains(name) { records.append(Record(name: name, code: "vSrn", value: .long(1))) }
        }
        return isChanged || grouped.count < wanted.count || marked.count < wanted.count
    }

    /// The settings of the icon view or of the list view are a property list of their own.
    private static func sort(_ record: inout Record, _ key: String, _ sort: FolderSort) -> Bool {
        guard case .data(let data) = record.value,
              var list = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any],
              list[key] as? String != sort.rawValue else { return false }
        list[key] = sort.rawValue
        guard let new = try? PropertyListSerialization.data(fromPropertyList: list, format: .binary, options: 0) else { return false }
        record.value = .data(new)
        return true
    }
}
