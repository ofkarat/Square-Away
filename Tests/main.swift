// Square Away. © 2026 Karat. All rights reserved. See LICENSE.md.

import Foundation

// Runs every automatic test: Scripts/test.sh
// The Command Line Tools have no XCTest, so this is a small runner of its own. The tests close no program,
// move no window and never touch the user's settings or folders: everything goes to a temporary folder.

// Whatever a test sets going, the Mac stays as it is.
setenv("SQUAREAWAY_DRY_RUN", "1", 1)
let testRoot = FileManager.default.temporaryDirectory.appendingPathComponent("SquareAwayTests-\(getpid())", isDirectory: true)
AppPaths.root = testRoot
AppPaths.defaults = UserDefaults(suiteName: "com.ofkarat.squareaway.tests.app.\(getpid())")!
// test.sh builds the resources first; they are the same as in the app.
let repository = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
Loc.resources = Bundle(path: CommandLine.arguments[1])!

// This copy only shows how the app quits. It begins from the run loop, like a real one: within a task it would hold up the main queue.
if CommandLine.arguments.count > 3, let way = QuitTrial(rawValue: CommandLine.arguments[3]) {
    RunLoop.main.perform { MainActor.assumeIsolated { way.run() } }
    while true { try? await Task.sleep(nanoseconds: 1_000_000_000) }
}

var checks = 0
var failures: [String] = []
private var currentTest = ""

func expect(_ condition: Bool, _ message: @autoclosure () -> String = "", file: String = #file, line: Int = #line) {
    checks += 1
    if !condition { failures.append("\(currentTest): \((file as NSString).lastPathComponent):\(line) \(message())") }
}

func equal<T: Equatable>(_ a: T, _ b: T, _ message: @autoclosure () -> String = "", file: String = #file, line: Int = #line) {
    expect(a == b, "\(message()) got \(a), expected \(b)", file: file, line: line)
}

/// What the code says in quotes after the given words.
func quoted(after start: String) throws -> Set<String> {
    let pattern = try NSRegularExpression(pattern: "(?:\(start))\"((?:[^\"\\\\]|\\\\.)*)\"")
    let files = FileManager.default.enumerator(at: repository.appendingPathComponent("Sources"), includingPropertiesForKeys: nil)!
    var found: Set<String> = []
    for case let file as URL in files where file.pathExtension == "swift" {
        let code = try String(contentsOf: file, encoding: .utf8)
        for match in pattern.matches(in: code, range: NSRange(code.startIndex..., in: code)) {
            found.insert(code[Range(match.range(at: 1), in: code)!].replacingOccurrences(of: "\\\"", with: "\""))
        }
    }
    return found
}

@MainActor func test(_ name: String, _ body: () async throws -> Void) async {
    currentTest = name
    let before = failures.count
    do { try await body() } catch { failures.append("\(name): threw \(error)") }
    print(failures.count == before ? "  ok    \(name)" : "  FAIL  \(name)")
}

print("Folders")
await storeTests()
await folderTests()
await gitListTests()
print("Windows")
await layoutTests()
await windowTests()
await ownWindowTests()
await shortcutTests()
print("Displays")
await displayTests()
await filmTests()
await tourTests()
print("Programs")
await planTests()
await setTests()
await pairTests()
await removalTests()
print("Settings")
await settingsTests()
await keyTests()
await quitTests()
print("Updates")
await updateTests()
print("Languages")
await languageTests()
print("Addresses")
await addressTests()
print("Themes")
await themeTests()

try? FileManager.default.removeItem(at: testRoot)
AppPaths.defaults.removePersistentDomain(forName: "com.ofkarat.squareaway.tests.app.\(getpid())")

if failures.isEmpty {
    print("\nAll tests passed (\(checks) checks)")
    exit(0)
}
print("\n\(failures.count) failure(s):")
failures.forEach { print("  " + $0) }
exit(1)
