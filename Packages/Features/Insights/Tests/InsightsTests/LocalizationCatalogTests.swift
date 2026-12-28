import Foundation
import Testing

/// Insights is used in Romanian: a string missing from the catalog, or without a Romanian
/// translation, shows up in English.
struct LocalizationCatalogTests {
    private static let sources = URL(filePath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appending(path: "Sources/Insights")

    private static func catalog() throws -> [String: Any] {
        let data = try Data(contentsOf: sources.appending(path: "Resources/Localizable.xcstrings"))
        return try #require(
            (try JSONSerialization.jsonObject(with: data) as? [String: Any])?["strings"] as? [String: Any]
        )
    }

    @Test func `Every catalog string has a Romanian translation`() throws {
        let strings = try Self.catalog()
        let untranslated = strings.compactMap { key, entry -> String? in
            let localizations = (entry as? [String: Any])?["localizations"] as? [String: Any]
            return localizations?["ro"] == nil ? key : nil
        }

        #expect(strings.isEmpty == false)
        #expect(untranslated.sorted() == [])
    }

    @Test func `Every plain localized literal in the sources is in the catalog`() throws {
        let keys = Set(try Self.catalog().keys)
        let files = try #require(FileManager.default.enumerator(at: Self.sources, includingPropertiesForKeys: nil))
        var literals: Set<String> = []
        for case let file as URL in files where file.pathExtension == "swift" {
            let source = try String(contentsOf: file, encoding: .utf8)
            let matches = source.matches(of: /(?:Text|String)\((?:localized: )?"((?:[^"\\]|\\.)*)", bundle: \.module/)
            literals.formUnion(matches.map { String($0.1) }.filter { !$0.contains("\\(") })
        }

        #expect(literals.isEmpty == false)
        #expect(literals.subtracting(keys).sorted() == [])
    }
}
