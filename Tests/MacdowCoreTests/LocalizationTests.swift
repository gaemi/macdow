import Foundation
import Testing

/// The interface text lives outside the code, in one table per language, and nothing at build
/// time ties the tables to the source. These tests do: a key that is missing from a table would
/// silently show up in English.
@Suite struct LocalizationTests {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private static let resources = root.appendingPathComponent("Resources")

    /// The text of every `L("…")` in the app's sources.
    private static func keysInSource() throws -> Set<String> {
        let folder = root.appendingPathComponent("Sources/macdow")
        let pattern = try NSRegularExpression(pattern: #"\bL\(\s*"((?:[^"\\]|\\.)*)"\s*\)"#)
        var keys = Set<String>()
        for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) where file.pathExtension == "swift" {
            let text = try String(contentsOf: file, encoding: .utf8)
            for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                keys.insert(String(text[Range(match.range(at: 1), in: text)!]))
            }
        }
        return keys
    }

    private static func tables() throws -> [String: [String: String]] {
        var tables = [String: [String: String]]()
        for folder in try FileManager.default.contentsOfDirectory(at: resources, includingPropertiesForKeys: nil) where folder.pathExtension == "lproj" {
            let data = try Data(contentsOf: folder.appendingPathComponent("Localizable.strings"))
            let table = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String]
            tables[folder.deletingPathExtension().lastPathComponent] = try #require(table)
        }
        return tables
    }

    private static func placeholders(in text: String) -> Int {
        text.components(separatedBy: "%@").count - 1
    }

    @Test func everyLanguageHasExactlyTheKeysTheSourceUses() throws {
        let keys = try Self.keysInSource()
        #expect(keys.count > 40)
        let tables = try Self.tables()
        #expect(tables["en"] != nil)
        for (language, table) in tables {
            let missing = keys.subtracting(table.keys).sorted()
            let unused = Set(table.keys).subtracting(keys).sorted()
            #expect(missing.isEmpty, "\(language) is missing \(missing)")
            #expect(unused.isEmpty, "\(language) has text the source no longer uses: \(unused)")
        }
    }

    @Test func translationsAreFilledInAndKeepTheirPlaceholders() throws {
        for (language, table) in try Self.tables() {
            for (key, value) in table {
                #expect(!value.trimmingCharacters(in: .whitespaces).isEmpty, "\(language): \(key)")
                #expect(Self.placeholders(in: key) == Self.placeholders(in: value), "\(language): \(key)")
            }
        }
    }

    @Test func englishIsTheSourceText() throws {
        let english = try #require(try Self.tables()["en"])
        for (key, value) in english { #expect(key == value) }
    }

    @Test func theBundleDeclaresEveryLanguageItShips() throws {
        let data = try Data(contentsOf: Self.resources.appendingPathComponent("Info.plist"))
        let info = try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        let declared = try #require(info["CFBundleLocalizations"] as? [String])
        #expect(Set(declared) == Set(try Self.tables().keys))
        #expect(info["CFBundleDevelopmentRegion"] as? String == "en")
    }
}
