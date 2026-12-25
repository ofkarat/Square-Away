// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

/// The file ".DS_Store", in which Finder keeps the view of the folders inside a folder: a B-tree of records
/// in a file divided into blocks by a buddy allocator. Everything that is not understood is carried over as it is.
struct DSStore {
    struct Record: Equatable {
        enum Value: Equatable {
            case bool(Bool), long(UInt32), short(UInt32), type(UInt32), complex(UInt64), date(UInt64), text(String), data(Data)
        }

        /// The name of a folder or a file; "." is the folder itself.
        var name: String
        /// Four letters: what the record is about.
        var code: String
        var value: Value
    }

    enum Failure: Error { case damaged, tooLarge }

    static let page = 4096
    var records: [Record]
    /// The tree is as Finder makes it. Otherwise it has to be written anew.
    private(set) var isSound = true

    init(records: [Record] = []) { self.records = records }

    // MARK: Reading

    init(_ data: Data) throws {
        var head = Reader(data, 0, 36)
        guard try head.u32() == 1, try head.code() == "Bud1" else { throw Failure.damaged }
        let offset = Int(try head.u32()), size = Int(try head.u32())
        guard Int(try head.u32()) == offset else { throw Failure.damaged }
        var root = Reader(data, offset + 4, size)
        let count = Int(try root.u32())
        _ = try root.u32()
        guard count < 1 << 20 else { throw Failure.damaged }
        var blocks: [Int] = []
        for _ in 0..<count { blocks.append(Int(try root.u32())) }
        try root.skip(4 * ((count + 255) & ~255 - count))
        var start: Int?
        for _ in 0..<Int(try root.u32()) {
            let name = try root.bytes(Int(try root.u8()))
            let block = Int(try root.u32())
            if String(decoding: name, as: UTF8.self) == "DSDB" { start = block }
        }
        func block(_ number: Int) throws -> Reader {
            guard blocks.indices.contains(number), blocks[number] != 0 else { throw Failure.damaged }
            return Reader(data, blocks[number] & ~31 + 4, 1 << (blocks[number] & 31))
        }
        guard let start else { throw Failure.damaged }
        var super_ = try block(start)
        let rootNode = Int(try super_.u32()), levels = Int(try super_.u32()), total = Int(try super_.u32()), nodes = Int(try super_.u32())

        var found: [Record] = [], visited = 0, depth: Int?
        func walk(_ number: Int, _ level: Int) throws {
            visited += 1
            // A tree that leads back to itself never ends.
            guard visited <= blocks.count, level < 32 else { throw Failure.damaged }
            var node = try block(number)
            let last = Int(try node.u32()), count = Int(try node.u32())
            if last == 0 {
                depth = max(depth ?? 0, level)
                for _ in 0..<count { found.append(try node.record()) }
            } else {
                for _ in 0..<count {
                    try walk(Int(try node.u32()), level + 1)
                    found.append(try node.record())
                }
                try walk(last, level + 1)
            }
        }
        try walk(rootNode, 0)
        records = found
        isSound = levels == (depth ?? 0) && nodes == visited && total == found.count
    }

    // MARK: Writing

    /// Records in the order Finder looks them up in.
    static func isBefore(_ a: Record, _ b: Record) -> Bool {
        let x = Array(a.name.lowercased().utf16), y = Array(b.name.lowercased().utf16)
        if x != y { return x.lexicographicallyPrecedes(y) }
        return a.code < b.code
    }

    func encoded() throws -> Data {
        var file = Allocator()
        let head = file.allocate(20)
        let sorted = records.sorted(by: Self.isBefore).map { (record: $0, data: Self.encode($0)) }
        var nodes = 0

        func write(_ items: ArraySlice<Data>, _ children: [Int]?) -> Int {
            var page = Data()
            page.append(u32: UInt32(children?.last ?? 0))
            page.append(u32: UInt32(items.count))
            for (index, item) in items.enumerated() {
                if let children { page.append(u32: UInt32(children[index])) }
                page.append(item)
            }
            page.append(Data(count: Self.page - page.count))
            nodes += 1
            let block = file.allocate(Self.page)
            file.write(page, to: block)
            return block
        }

        /// One level of the tree; what does not fit into one page is divided, and the records between the pages go one level up.
        func build(_ items: [Data], _ children: [Int]?, _ level: Int) throws -> (Int, Int) {
            let pointer = children == nil ? 0 : 4
            if items.reduce(8, { $0 + $1.count + pointer }) <= Self.page { return (write(items[...], children), level) }
            var pages: [Int] = [], between: [Data] = [], start = 0, size = 8, index = 0
            func close(_ end: Int) { pages.append(write(items[start..<end], children.map { Array($0[start...end]) })) }
            while index < items.count {
                let need = items[index].count + pointer
                guard need + 8 <= Self.page else { throw Failure.tooLarge }
                if size + need > Self.page {
                    // Something has to be left to the right of the divider.
                    let divider = index < items.count - 1 ? index : index - 1
                    guard divider > start else { throw Failure.tooLarge }
                    close(divider)
                    between.append(items[divider])
                    start = divider + 1
                    index = start
                    size = 8
                } else {
                    size += need
                    index += 1
                }
            }
            close(items.count)
            return try build(between, pages, level + 1)
        }

        let (root, levels) = try build(sorted.map(\.data), nil, 0)
        var info = Data()
        for number in [root, levels, sorted.count, nodes, Self.page] { info.append(u32: UInt32(number)) }
        file.write(info, to: head)
        return file.finish(table: ["DSDB": head])
    }

    private static func encode(_ record: Record) -> Data {
        var data = Data()
        data.append(text: record.name)
        data.append(contentsOf: Array(record.code.utf8))
        switch record.value {
        case .bool(let value): data.append(contentsOf: Array("bool".utf8)); data.append(value ? 1 : 0)
        case .long(let value): data.append(contentsOf: Array("long".utf8)); data.append(u32: value)
        case .short(let value): data.append(contentsOf: Array("shor".utf8)); data.append(u32: value)
        case .type(let value): data.append(contentsOf: Array("type".utf8)); data.append(u32: value)
        case .complex(let value): data.append(contentsOf: Array("comp".utf8)); data.append(u64: value)
        case .date(let value): data.append(contentsOf: Array("dutc".utf8)); data.append(u64: value)
        case .text(let value): data.append(contentsOf: Array("ustr".utf8)); data.append(text: value)
        case .data(let value): data.append(contentsOf: Array("blob".utf8)); data.append(u32: UInt32(value.count)); data.append(value)
        }
        return data
    }
}

/// A part of the file, read from its beginning to its end.
private struct Reader {
    private let data: Data
    private var place: Int
    private let end: Int

    init(_ data: Data, _ start: Int, _ size: Int) {
        self.data = data
        place = data.startIndex + max(0, start)
        end = min(data.endIndex, data.startIndex + max(0, start) + max(0, size))
    }

    mutating func skip(_ count: Int) throws {
        guard count >= 0, place + count <= end else { throw DSStore.Failure.damaged }
        place += count
    }

    mutating func bytes(_ count: Int) throws -> Data {
        let start = place
        try skip(count)
        return data[start..<place]
    }

    mutating func u8() throws -> UInt8 { try bytes(1).first! }
    mutating func u32() throws -> UInt32 { try bytes(4).reduce(0) { $0 << 8 | UInt32($1) } }
    mutating func u64() throws -> UInt64 { try bytes(8).reduce(0) { $0 << 8 | UInt64($1) } }
    mutating func code() throws -> String { String(decoding: try bytes(4), as: UTF8.self) }

    mutating func text() throws -> String {
        let raw = [UInt8](try bytes(2 * Int(try u32())))
        return String(decoding: stride(from: 0, to: raw.count, by: 2).map { UInt16(raw[$0]) << 8 | UInt16(raw[$0 + 1]) }, as: UTF16.self)
    }

    mutating func record() throws -> DSStore.Record {
        let name = try text(), code = try code(), type = try self.code()
        let value: DSStore.Record.Value
        switch type {
        case "bool": value = .bool(try u8() != 0)
        case "long": value = .long(try u32())
        case "shor": value = .short(try u32())
        case "type": value = .type(try u32())
        case "comp": value = .complex(try u64())
        case "dutc": value = .date(try u64())
        case "ustr": value = .text(try text())
        case "blob": value = .data(Data(try bytes(Int(try u32()))))
        default: throw DSStore.Failure.damaged
        }
        return DSStore.Record(name: name, code: code, value: value)
    }
}

/// Divides the file into blocks whose sizes are powers of two.
private struct Allocator {
    private var file = Data()
    /// Number 0 is the block with this list itself.
    private var blocks = [0]
    private var free: [[Int]] = Array(repeating: [], count: 32)

    init() {
        // The first 32 bytes belong to the header; the rest is free: one block of every size up to 2 GB.
        for width in 5..<31 { free[width] = [1 << width] }
    }

    private static func width(_ size: Int) -> Int {
        var width = 5
        while 1 << width < size { width += 1 }
        return width
    }

    private mutating func take(_ size: Int) -> Int {
        let wanted = Self.width(size)
        var width = wanted
        while free[width].isEmpty { width += 1 }
        while width > wanted {
            let offset = free[width].removeFirst()
            width -= 1
            free[width] = [offset, offset ^ (1 << width)]
        }
        return free[wanted].removeFirst() | wanted
    }

    mutating func allocate(_ size: Int) -> Int {
        blocks.append(take(size))
        return blocks.count - 1
    }

    mutating func write(_ data: Data, to block: Int) { write(data, at: blocks[block] & ~31 + 4) }

    private mutating func write(_ data: Data, at place: Int) {
        if file.count < place + data.count { file.append(Data(count: place + data.count - file.count)) }
        file.replaceSubrange(place..<place + data.count, with: data)
    }

    mutating func finish(table: [String: Int]) -> Data {
        func list() -> Data {
            var data = Data()
            data.append(u32: UInt32(blocks.count))
            data.append(u32: 0)
            for block in blocks { data.append(u32: UInt32(block)) }
            data.append(Data(count: 4 * ((blocks.count + 255) & ~255 - blocks.count)))
            data.append(u32: UInt32(table.count))
            for (name, block) in table.sorted(by: { $0.key < $1.key }) {
                data.append(UInt8(name.utf8.count))
                data.append(contentsOf: Array(name.utf8))
                data.append(u32: UInt32(block))
            }
            for row in free {
                data.append(u32: UInt32(row.count))
                for offset in row { data.append(u32: UInt32(offset)) }
            }
            return data
        }
        // Taking the block changes the list by a few numbers, so there is some room to spare.
        blocks[0] = take(list().count + 256)
        let root = list()
        write(root, to: 0)
        var head = Data()
        head.append(u32: 1)
        head.append(contentsOf: Array("Bud1".utf8))
        let offset = UInt32(blocks[0] & ~31)
        head.append(u32: offset)
        head.append(u32: UInt32(root.count))
        head.append(u32: offset)
        head.append(contentsOf: [0, 0, 0x10, 0x0C, 0, 0, 0, 0x87, 0, 0, 0x20, 0x0B, 0, 0, 0, 0])
        write(head, at: 0)
        // Finder expects a block to be there as a whole.
        let end = blocks.map { $0 & ~31 + 1 << ($0 & 31) + 4 }.max() ?? 0
        if file.count < end { file.append(Data(count: end - file.count)) }
        return file
    }
}

private extension Data {
    mutating func append(u32 value: UInt32) { for shift in stride(from: 24, through: 0, by: -8) { append(UInt8(truncatingIfNeeded: value >> UInt32(shift))) } }
    mutating func append(u64 value: UInt64) { append(u32: UInt32(value >> 32)); append(u32: UInt32(truncatingIfNeeded: value)) }

    mutating func append(text: String) {
        let units = Array(text.utf16)
        append(u32: UInt32(units.count))
        for unit in units { append(UInt8(unit >> 8)); append(UInt8(unit & 255)) }
    }
}
