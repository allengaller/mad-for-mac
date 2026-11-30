import Darwin
import Foundation

/// Minimal assertion harness shared by every suite. Plain swiftc by design —
/// `make test` must work on Command Line Tools, where XCTest isn't available.
final class TestRunner {
    private var checks = 0
    private var failures = 0
    private var suite = ""

    func begin(_ name: String) {
        suite = name
        print("— \(name)")
    }

    func check(_ condition: Bool, _ name: String,
               file: StaticString = #filePath, line: UInt = #line) {
        checks += 1
        guard !condition else { return }
        failures += 1
        print("FAIL  \(suite) · \(name)  (\(file):\(line))")
    }

    func equal<T: Equatable>(_ actual: T, _ expected: T, _ name: String,
                             file: StaticString = #filePath, line: UInt = #line) {
        checks += 1
        guard actual != expected else { return }
        failures += 1
        print("""
        FAIL  \(suite) · \(name)  (\(file):\(line))
              got:      \(String(describing: actual))
              expected: \(String(describing: expected))
        """)
    }

    func finish() -> Never {
        print(failures == 0
              ? "OK: \(checks) checks passed"
              : "FAILED: \(failures)/\(checks) checks")
        exit(failures == 0 ? 0 : 1)
    }
}

/// Fresh private directory for filesystem-touching suites. Callers remove it
/// in a `defer`; suites run to completion before `finish()` exits.
func makeTemporaryDirectory() -> URL {
    let url = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("madreader-tests-\(UUID().uuidString)", isDirectory: true)
    try! FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}