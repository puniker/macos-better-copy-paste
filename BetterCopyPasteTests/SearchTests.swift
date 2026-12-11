import XCTest
@testable import BetterCopyPaste

final class SearchTests: XCTestCase {
    private var temporary: TemporaryStore!
    private var store: ClipStore { temporary.store }

    override func setUpWithError() throws {
        try super.setUpWithError()
        temporary = try TemporaryStore()
    }

    override func tearDown() {
        temporary.remove()
        temporary = nil
        super.tearDown()
    }

    private func search(_ query: String, offset: Int = 0, limit: Int = 100) async throws -> [String] {
        try await store.search(query: query, offset: offset, limit: limit).map(\.preview)
    }

    func testEmptyOrBlankQueryReturnsNothing() async throws {
        try await temporary.insert(["hello"])
        let empty = try await search("")
        let blank = try await search("  \n\t ")
        XCTAssertEqual(empty, [])
        XCTAssertEqual(blank, [])
    }

    func testCaseAndDiacriticInsensitive() async throws {
        try await temporary.insert(["Café con leche", "HELLO there", "unrelated"])
        let cafe = try await search("cafe")
        let accented = try await search("CAFÉ")
        let hello = try await search("hello")
        XCTAssertEqual(cafe, ["Café con leche"])
        XCTAssertEqual(accented, ["Café con leche"])
        XCTAssertEqual(hello, ["HELLO there"])
    }

    func testPrefixMatching() async throws {
        try await temporary.insert(["hello world", "help me", "other"])
        let results = try await search("hel")
        XCTAssertEqual(results, ["help me", "hello world"])
        let wor = try await search("wor")
        XCTAssertEqual(wor, ["hello world"])
    }

    func testMultipleTokensAreANDed() async throws {
        try await temporary.insert(["red apple", "green apple", "red car"])
        let results = try await search("apple red")
        XCTAssertEqual(results, ["red apple"])
    }

    func testOperatorsAndQuotesAreMatchedLiterally() async throws {
        try await temporary.insert(["say \"hi\" AND bye", "foo-bar baz", "NOT this", "x*y (z)"])
        for query in ["\"", "\"hi", "AND", "-foo", "*", "(", "NOT", "NEAR(", "a:b", "^x", "\"\"\"", "foo -bar", "OR"] {
            do {
                _ = try await search(query)
            } catch {
                XCTFail("Query \(query) threw \(error)")
            }
        }
        let and = try await search("AND")
        XCTAssertEqual(and, ["say \"hi\" AND bye"])
        let dash = try await search("-foo")
        XCTAssertEqual(dash, ["foo-bar baz"])
        let quoted = try await search("\"hi\"")
        XCTAssertEqual(quoted, ["say \"hi\" AND bye"])
    }

    func testSymbolOnlyQueryUsesLiteralLikeFallback() async throws {
        try await temporary.insert(["100% sure", "1000 items", "a_b", "ab", "back\\slash"])
        let percent = try await search("%")
        XCTAssertEqual(percent, ["100% sure"])
        let underscore = try await search("_")
        XCTAssertEqual(underscore, ["a_b"])
        let backslash = try await search("\\")
        XCTAssertEqual(backslash, ["back\\slash"])
    }

    func testPinnedResultsComeFirst() async throws {
        let items = try await temporary.insert(["note one", "note two", "note three"])
        try await store.setPinned(true, id: items[0].id)
        let results = try await search("note")
        XCTAssertEqual(results, ["note one", "note three", "note two"])
    }

    func testSearchPagination() async throws {
        try await temporary.insert((0..<25).map { "match \($0)" } + ["other"])
        let first = try await store.search(query: "match", offset: 0, limit: 10)
        let second = try await store.search(query: "match", offset: 10, limit: 10)
        let third = try await store.search(query: "match", offset: 20, limit: 10)
        XCTAssertEqual([first.count, second.count, third.count], [10, 10, 5])
        let ids = (first + second + third).map(\.id)
        XCTAssertEqual(Set(ids).count, 25)
        XCTAssertEqual(first.first?.preview, "match 24")
    }

    func testQueryBuilders() {
        XCTAssertEqual(ClipStore.searchTokens(in: "  a  b\tc\n"), ["a", "b", "c"])
        XCTAssertEqual(ClipStore.ftsQuery(for: ["say", "\"hi\""]), "\"say\"* \"\"\"hi\"\"\"*")
        XCTAssertEqual(ClipStore.likePattern(for: "100%_\\"), "%100\\%\\_\\\\%")
    }

    // MARK: Substring and CJK

    func testTrigramIndexIsAvailable() {
        XCTAssertTrue(store.isTrigramAvailable, "macOS 13+ ships SQLite 3.39 or newer")
    }

    func testSubstringMatchesInsideWords() async throws {
        try await temporary.insert(["TypeScript handbook", "plain text"])
        let upper = try await search("Script")
        let lower = try await search("script")
        XCTAssertEqual(upper, ["TypeScript handbook"])
        XCTAssertEqual(lower, ["TypeScript handbook"])
    }

    func testJapaneseTwoCharacterTermUsesLike() async throws {
        try await temporary.insert(["今日は良い天気です", "明日は雨"])
        let results = try await search("天気")
        XCTAssertEqual(results, ["今日は良い天気です"])
    }

    func testJapaneseThreeCharacterTermUsesTrigram() async throws {
        try await temporary.insert(["今日は良い天気です", "明日は雨"])
        let results = try await search("良い天")
        XCTAssertEqual(results, ["今日は良い天気です"])
    }

    func testUnaccentedTermFindsAccentedWord() async throws {
        try await temporary.insert(["Café con leche", "Tea"])
        let results = try await search("cafe")
        XCTAssertEqual(results, ["Café con leche"])
    }

    func testMixedTermsArePagedWithoutDuplicates() async throws {
        let texts = (0..<23).map { "TypeScript note \($0) 天気 100%" } + ["TypeScript only", "天気 only"]
        try await temporary.insert(texts)
        var ids: [Int64] = []
        for offset in stride(from: 0, to: 30, by: 7) {
            ids += try await store.search(query: "script 天気 % no", offset: offset, limit: 7).map(\.id)
        }
        XCTAssertEqual(ids.count, 23)
        XCTAssertEqual(Set(ids).count, 23)
    }

    func testSearchPredicates() {
        XCTAssertEqual(ClipStore.searchPredicate(for: "%", useFTS: true, useTrigram: true).sql, "c.text LIKE ? ESCAPE '\\'")
        let short = ClipStore.searchPredicate(for: "ab", useFTS: true, useTrigram: true)
        XCTAssertFalse(short.sql.contains("LIKE"))
        XCTAssertFalse(short.sql.contains("clips_trigram"))
        XCTAssertTrue(ClipStore.searchPredicate(for: "天気", useFTS: true, useTrigram: true).sql.contains("LIKE"))
        XCTAssertTrue(ClipStore.searchPredicate(for: "abc", useFTS: true, useTrigram: true).sql.contains("clips_trigram"))
        let withoutTrigram = ClipStore.searchPredicate(for: "abc", useFTS: true, useTrigram: false).sql
        XCTAssertFalse(withoutTrigram.contains("clips_trigram"))
        XCTAssertTrue(withoutTrigram.contains("LIKE"))
        XCTAssertTrue(ClipStore.containsUnspacedScript("ภาษาไทย"))
        XCTAssertTrue(ClipStore.containsUnspacedScript("한국"))
        XCTAssertFalse(ClipStore.containsUnspacedScript("hello"))
    }

    func testMigrationFromV2BuildsTrigramIndexForExistingRows() async throws {
        let url = temporary.directory.appendingPathComponent("v2.sqlite")
        do {
            let database = try SQLiteDatabase(url: url)
            try Schema.migrate(database, upTo: 2)
            XCTAssertFalse(try Schema.hasTrigramIndex(in: database))
            try database.run(
                """
                INSERT INTO clips (kind, text, preview, content_hash, pinned, created_at, updated_at)
                VALUES ('text', 'JavaScript snippet', 'JavaScript snippet', 'hash-v2', 0, 10, 20)
                """
            )
        }

        let database = try SQLiteDatabase(url: url)
        let migrated = try ClipStore(database: database)
        XCTAssertEqual(try database.userVersion(), 3)
        XCTAssertTrue(migrated.isTrigramAvailable)
        let trigram = try database.query(
            "SELECT rowid FROM clips_trigram WHERE clips_trigram MATCH ?", ["\"script\""]
        ) { $0.int64(at: 0) }
        XCTAssertEqual(trigram.count, 1)
        let results = try await migrated.search(query: "Script", offset: 0, limit: 10)
        XCTAssertEqual(results.map(\.preview), ["JavaScript snippet"])
    }

    func testMissingTrigramIndexIsRepairedOnOpen() async throws {
        try await temporary.insert(["TypeScript handbook"])
        try temporary.database.execute(
            """
            DROP TRIGGER clips_trigram_ai;
            DROP TRIGGER clips_trigram_ad;
            DROP TRIGGER clips_trigram_au;
            DROP TABLE clips_trigram;
            """
        )
        XCTAssertFalse(try Schema.hasTrigramIndex(in: temporary.database))
        XCTAssertEqual(try temporary.database.userVersion(), 3)

        let reopened = try ClipStore(database: temporary.database)

        XCTAssertTrue(reopened.isTrigramAvailable)
        let results = try await reopened.search(query: "Script", offset: 0, limit: 10)
        XCTAssertEqual(results.map(\.preview), ["TypeScript handbook"])
    }
}
