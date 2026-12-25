import Foundation
import os

/// Logs to the unified log (subsystem `macdow`), and to stderr as well when launched with `--verbose`.
///
/// Window titles can hold private text (a document's name, a page's title), so they are only ever
/// logged in a `--verbose` run, which someone started on purpose.
enum Log {
    static var verbose = false
    private static let logger = Logger(subsystem: "macdow", category: "app")

    static func info(_ message: @autoclosure () -> String) {
        let text = message()
        logger.info("\(text, privacy: .public)")
        if verbose { FileHandle.standardError.write(Data("[macdow] \(text)\n".utf8)) }
    }

    static func error(_ message: @autoclosure () -> String) {
        let text = message()
        logger.error("\(text, privacy: .public)")
        FileHandle.standardError.write(Data("[macdow] error: \(text)\n".utf8))
    }
}
