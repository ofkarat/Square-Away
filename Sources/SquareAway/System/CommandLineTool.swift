// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

/// The small tools of macOS.
enum CommandLineTool {
    /// Runs a tool and returns everything it printed.
    static func output(_ path: String, _ arguments: [String]) -> String { run(path, arguments).output }

    /// "patience": a tool that takes longer is stopped.
    @discardableResult
    static func run(_ path: String, _ arguments: [String], patience: TimeInterval = 120) -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do { try process.run() } catch { return (-1, "") }
        let end = DispatchWorkItem { process.terminate() }
        DispatchQueue.global().asyncAfter(deadline: .now() + patience, execute: end)
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        end.cancel()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }
}
