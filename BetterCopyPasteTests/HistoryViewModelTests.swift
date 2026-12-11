import XCTest
@testable import BetterCopyPaste

@MainActor
final class HistoryViewModelTests: XCTestCase {
    private var temporary: TemporaryStore!

    override func setUp() async throws {
        try await super.setUp()
        temporary = try TemporaryStore()
    }

    override func tearDown() async throws {
        temporary.remove()
        temporary = nil
        try await super.tearDown()
    }

    private func makeViewModel() -> HistoryViewModel {
        HistoryViewModel(store: temporary.store)
    }

    @discardableResult
    private func insert(count: Int) async throws -> [ClipItem] {
        try await temporary.insert((0..<count).map { "item \($0)" })
    }

    func testShowingLoadsFirstPageAndSelectsFirstItem() async throws {
        let inserted = try await insert(count: 120)
        let viewModel = makeViewModel()

        viewModel.setVisible(true)
        await viewModel.pendingLoad?.value

        XCTAssertEqual(viewModel.items.count, HistoryViewModel.defaultPageSize)
        XCTAssertEqual(viewModel.items.first?.id, inserted.last?.id)
        XCTAssertEqual(viewModel.selectedID, inserted.last?.id)
        XCTAssertFalse(viewModel.isLoading)
    }

    func testLoadMoreReachesTheEndWithoutDuplicates() async throws {
        let inserted = try await insert(count: 120)
        let viewModel = makeViewModel()
        await viewModel.reload()

        await viewModel.loadMore()
        XCTAssertEqual(viewModel.items.count, 100)
        await viewModel.loadMore()
        XCTAssertEqual(viewModel.items.count, 120)
        await viewModel.loadMore()
        XCTAssertEqual(viewModel.items.count, 120)

        XCTAssertEqual(viewModel.items.map(\.id), inserted.reversed().map(\.id))
    }

    func testLoadMoreIfNeededOnlyTriggersForLastItem() async throws {
        try await insert(count: 60)
        let viewModel = makeViewModel()
        await viewModel.reload()

        viewModel.loadMoreIfNeeded(currentItem: viewModel.items[10])
        await viewModel.pendingLoad?.value
        XCTAssertEqual(viewModel.items.count, 50)

        let last = try XCTUnwrap(viewModel.items.last)
        viewModel.loadMoreIfNeeded(currentItem: last)
        await viewModel.pendingLoad?.value
        XCTAssertEqual(viewModel.items.count, 60)
    }

    func testChangesWhileHiddenReloadOnNextShow() async throws {
        try await insert(count: 3)
        let viewModel = makeViewModel()
        viewModel.setVisible(true)
        await viewModel.pendingLoad?.value
        viewModel.setVisible(false)

        let newest = try await temporary.insert(["newest"])[0]
        // Let the change notification arrive; a hidden list must not reload.
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(viewModel.items.count, 3)

        viewModel.setVisible(true)
        await viewModel.pendingLoad?.value
        XCTAssertEqual(viewModel.items.count, 4)
        XCTAssertEqual(viewModel.items.first?.id, newest.id)
        XCTAssertEqual(viewModel.selectedID, newest.id)
    }

    func testChangesWhileVisibleReloadAndKeepSelection() async throws {
        let inserted = try await insert(count: 3)
        let viewModel = makeViewModel()
        viewModel.setVisible(true)
        await viewModel.pendingLoad?.value
        viewModel.moveSelection(.down)
        XCTAssertEqual(viewModel.selectedID, inserted[1].id)

        try await temporary.insert(["newest"])
        await waitUntil { viewModel.items.count == 4 }
        XCTAssertEqual(viewModel.items.first?.preview, "newest")
        XCTAssertEqual(viewModel.selectedID, inserted[1].id)
    }

    func testShowingWithoutChangesResetsSelectionToFirst() async throws {
        let inserted = try await insert(count: 3)
        let viewModel = makeViewModel()
        viewModel.setVisible(true)
        await viewModel.pendingLoad?.value
        viewModel.moveSelection(.down)
        viewModel.setVisible(false)

        viewModel.setVisible(true)
        XCTAssertEqual(viewModel.selectedID, inserted.last?.id)
    }

    func testMoveSelectionStopsAtEdges() async throws {
        let inserted = try await insert(count: 3)
        let viewModel = makeViewModel()
        await viewModel.reload()
        let ids = inserted.reversed().map(\.id)

        viewModel.moveSelection(.up)
        XCTAssertEqual(viewModel.selectedID, ids[0])
        viewModel.moveSelection(.down)
        viewModel.moveSelection(.down)
        XCTAssertEqual(viewModel.selectedID, ids[2])
        viewModel.moveSelection(.down)
        XCTAssertEqual(viewModel.selectedID, ids[2])
        viewModel.moveSelection(.up)
        XCTAssertEqual(viewModel.selectedID, ids[1])
    }

    func testActivateSelectionCallsHandlerWithSelectedItem() async throws {
        let inserted = try await insert(count: 2)
        let viewModel = makeViewModel()
        await viewModel.reload()
        var activated: [Int64] = []
        viewModel.onActivate = { activated.append($0.id) }

        viewModel.moveSelection(.down)
        viewModel.activateSelection()
        XCTAssertEqual(activated, [inserted[0].id])
    }

    func testEmptyHistory() async throws {
        let viewModel = makeViewModel()
        await viewModel.reload()
        XCTAssertTrue(viewModel.items.isEmpty)
        XCTAssertNil(viewModel.selectedID)
        XCTAssertNil(viewModel.errorMessage)
        viewModel.moveSelection(.down)
        viewModel.activateSelection()
        XCTAssertNil(viewModel.selectedID)
    }

    // MARK: Search

    func testQueryIsDebouncedAndFiltersResults() async throws {
        try await temporary.insert(["apple pie", "banana bread", "apple juice"])
        let viewModel = makeViewModel()
        viewModel.setVisible(true)
        await viewModel.pendingLoad?.value

        viewModel.query = "ban"
        viewModel.query = "app"
        // Still unfiltered until the debounce elapses.
        XCTAssertEqual(viewModel.items.count, 3)
        await viewModel.pendingLoad?.value

        XCTAssertEqual(viewModel.items.map(\.preview), ["apple juice", "apple pie"])
        XCTAssertEqual(viewModel.selectedID, viewModel.items.first?.id)
        XCTAssertTrue(viewModel.isSearching)

        viewModel.query = "zzz"
        await viewModel.pendingLoad?.value
        XCTAssertTrue(viewModel.items.isEmpty)
        XCTAssertNil(viewModel.selectedID)
    }

    func testReopeningClearsQuery() async throws {
        try await temporary.insert(["apple", "banana"])
        let viewModel = makeViewModel()
        viewModel.setVisible(true)
        await viewModel.pendingLoad?.value
        viewModel.query = "apple"
        await viewModel.pendingLoad?.value
        XCTAssertEqual(viewModel.items.count, 1)
        viewModel.setVisible(false)

        viewModel.setVisible(true)
        XCTAssertEqual(viewModel.query, "")
        await viewModel.pendingLoad?.value
        XCTAssertEqual(viewModel.items.map(\.preview), ["banana", "apple"])
    }

    func testStoreChangesRefreshActiveSearch() async throws {
        try await temporary.insert(["apple"])
        let viewModel = makeViewModel()
        viewModel.setVisible(true)
        await viewModel.pendingLoad?.value
        viewModel.query = "apple"
        await viewModel.pendingLoad?.value

        try await temporary.insert(["apple tart", "pear"])
        await waitUntil { viewModel.items.count == 2 }
        XCTAssertEqual(viewModel.items.map(\.preview), ["apple tart", "apple"])
    }

    func testClearQueryReportsWhetherThereWasText() {
        let viewModel = makeViewModel()
        XCTAssertFalse(viewModel.clearQuery())
        viewModel.query = "x"
        XCTAssertTrue(viewModel.clearQuery())
        XCTAssertEqual(viewModel.query, "")
    }

    // MARK: Pin and delete

    func testPinningMovesRowToTopAndSelectionFollows() async throws {
        let inserted = try await insert(count: 3)
        let viewModel = makeViewModel()
        viewModel.setVisible(true)
        await viewModel.pendingLoad?.value
        let oldest = inserted[0]

        await viewModel.togglePin(oldest)
        await waitUntil { viewModel.items.first?.id == oldest.id }
        XCTAssertEqual(viewModel.items.first?.isPinned, true)
        XCTAssertEqual(viewModel.selectedID, oldest.id)

        let pinned = try XCTUnwrap(viewModel.items.first)
        await viewModel.togglePin(pinned)
        await waitUntil { viewModel.items.last?.id == oldest.id }
        XCTAssertEqual(viewModel.items.map(\.id), inserted.reversed().map(\.id))
        XCTAssertEqual(viewModel.selectedID, oldest.id)
    }

    func testDeleteSelectsNextOrPreviousRow() async throws {
        let inserted = try await insert(count: 3)
        let viewModel = makeViewModel()
        viewModel.setVisible(true)
        await viewModel.pendingLoad?.value
        let ids = inserted.reversed().map(\.id)

        // Middle row: the next one gets selected.
        viewModel.moveSelection(.down)
        await viewModel.deleteSelection()
        XCTAssertEqual(viewModel.selectedID, ids[2])
        XCTAssertEqual(viewModel.items.map(\.id), [ids[0], ids[2]])

        // Last row: the previous one gets selected.
        await viewModel.deleteSelection()
        XCTAssertEqual(viewModel.selectedID, ids[0])

        await waitUntil { viewModel.items.count == 1 }
        let count = try await temporary.store.count()
        XCTAssertEqual(count, 1)
    }

    func testClearUnpinnedKeepsPinnedRowsInList() async throws {
        let inserted = try await insert(count: 4)
        try await temporary.store.setPinned(true, id: inserted[1].id)
        let viewModel = makeViewModel()
        viewModel.setVisible(true)
        await viewModel.pendingLoad?.value

        try await temporary.store.clearUnpinned()
        await waitUntil { viewModel.items.count == 1 }
        XCTAssertEqual(viewModel.items.first?.id, inserted[1].id)
        XCTAssertEqual(viewModel.selectedID, inserted[1].id)
    }

    func testReopeningWithPendingChangesNeverActivatesAStaleEntry() async throws {
        try await insert(count: 3)
        let viewModel = makeViewModel()
        viewModel.setVisible(true)
        await viewModel.pendingLoad?.value
        viewModel.setVisible(false)
        var activated: [Int64] = []
        viewModel.onActivate = { activated.append($0.id) }

        let newest = try await temporary.insert(["newest"])[0]
        // Let the change notification mark the hidden view model dirty; the rows stay old.
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(viewModel.items.count, 3)

        viewModel.setVisible(true)
        XCTAssertNil(viewModel.selectedID)
        viewModel.activateSelection()
        viewModel.moveSelection(.down)
        viewModel.activateSelection()
        XCTAssertTrue(activated.isEmpty, "Return before the fresh page must not pick an old entry")

        await viewModel.pendingLoad?.value
        XCTAssertEqual(viewModel.selectedID, newest.id)
        viewModel.activateSelection()
        XCTAssertEqual(activated, [newest.id])
    }
}
