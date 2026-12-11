import Combine
import Foundation
import os

/// Paged, searchable, selectable view of the clipboard history for the panel.
@MainActor
final class HistoryViewModel: ObservableObject {
    enum Direction {
        case up
        case down
    }

    nonisolated static let defaultPageSize = 50
    nonisolated static let searchDebounceNanoseconds: UInt64 = 150_000_000

    @Published private(set) var items: [ClipItem] = []
    @Published var selectedID: Int64?
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    /// Reference for relative dates, refreshed every time the panel is shown.
    @Published private(set) var referenceDate = Date()
    /// Search text. Changes are debounced before querying the store.
    @Published var query = "" {
        didSet {
            guard query != oldValue, !isResettingQuery else { return }
            scheduleSearch()
        }
    }
    /// Incremented whenever the selected row should be scrolled into view.
    @Published private(set) var scrollToken = 0
    /// Incremented whenever the search field should take focus.
    @Published private(set) var focusToken = 0

    /// Called when the user picks an entry (click or Return).
    var onActivate: ((ClipItem) -> Void)?

    private let store: ClipStore
    private let pageSize: Int
    private let logger = Logger(subsystem: AppPaths.bundleIdentifier, category: "History")

    private var isVisible = false
    private var isDirty = true
    private var hasMore = true
    private var isLoadingMore = false
    private var isResettingQuery = false
    /// Set when the panel is shown with outdated rows: picking is ignored until the first fresh
    /// page arrives, so an immediate Return never pastes a stale entry.
    private(set) var isAwaitingFreshPage = false
    /// Trimmed query the loaded `items` correspond to (empty: whole history).
    private var loadedQuery = ""
    /// Incremented by every reload so late responses from older loads are discarded.
    private var generation = 0
    private var debounceTask: Task<Void, Never>?
    private var storeObservation: AnyCancellable?

    /// The most recently started load, exposed so tests can await it.
    private(set) var pendingLoad: Task<Void, Never>?

    init(store: ClipStore, pageSize: Int = HistoryViewModel.defaultPageSize, notificationCenter: NotificationCenter = .default) {
        self.store = store
        self.pageSize = max(pageSize, 1)
        storeObservation = notificationCenter
            .publisher(for: ClipStore.didChangeNotification, object: store)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.storeDidChange()
                }
            }
    }

    var selectedItem: ClipItem? {
        guard let selectedID else { return nil }
        return items.first { $0.id == selectedID }
    }

    /// Whether the list is filtered by a search.
    var isSearching: Bool {
        !Self.normalized(query).isEmpty
    }

    // MARK: Visibility

    /// Called by the panel controller when the panel is shown or hidden. Showing clears any
    /// previous search.
    func setVisible(_ visible: Bool) {
        isVisible = visible
        guard visible else { return }
        referenceDate = Date()
        focusToken += 1
        if !query.isEmpty {
            clearQueryWithoutSearching()
        }
        if isDirty || !loadedQuery.isEmpty {
            selectedID = nil
            isAwaitingFreshPage = true
            startReload(keepingSelection: false)
        } else {
            selectedID = items.first?.id
            scrollToken += 1
        }
    }

    /// Clears the search. Returns `false` if there was nothing to clear.
    @discardableResult
    func clearQuery() -> Bool {
        guard !query.isEmpty else { return false }
        query = ""
        return true
    }

    private func clearQueryWithoutSearching() {
        isResettingQuery = true
        query = ""
        isResettingQuery = false
        debounceTask?.cancel()
    }

    private func storeDidChange() {
        if isVisible {
            startReload(keepingSelection: true)
        } else {
            isDirty = true
        }
    }

    // MARK: Loading

    /// Restarts paging from the first page and selects the first entry.
    func reload() async {
        await load(keepingSelection: false)
    }

    private func scheduleSearch() {
        debounceTask?.cancel()
        let task = Task { [weak self] in
            try? await Task.sleep(nanoseconds: Self.searchDebounceNanoseconds)
            guard !Task.isCancelled else { return }
            await self?.load(keepingSelection: false)
        }
        debounceTask = task
        pendingLoad = task
    }

    private func startReload(keepingSelection: Bool) {
        isLoading = true
        pendingLoad = Task { [weak self] in
            await self?.load(keepingSelection: keepingSelection)
        }
    }

    private func load(keepingSelection: Bool) async {
        generation += 1
        let currentGeneration = generation
        let currentQuery = Self.normalized(query)
        isDirty = false
        isLoading = true
        // When refreshing in place, reload as many rows as are shown so the list does not shrink.
        let limit = keepingSelection ? max(pageSize, items.count) : pageSize

        do {
            let page = try await fetch(query: currentQuery, offset: 0, limit: limit)
            guard currentGeneration == generation else { return }
            items = page
            isAwaitingFreshPage = false
            loadedQuery = currentQuery
            hasMore = page.count == limit
            errorMessage = nil
            if !keepingSelection || !page.contains(where: { $0.id == selectedID }) {
                selectedID = page.first?.id
            }
            scrollToken += 1
        } catch {
            guard currentGeneration == generation else { return }
            logger.error("Could not load history: \(String(describing: error), privacy: .public)")
            errorMessage = String(localized: "The history could not be loaded.")
        }
        isLoading = false
    }

    private func fetch(query: String, offset: Int, limit: Int) async throws -> [ClipItem] {
        if query.isEmpty {
            return try await store.fetchPage(offset: offset, limit: limit)
        }
        return try await store.search(query: query, offset: offset, limit: limit)
    }

    /// Loads the next page when `currentItem` is the last loaded entry.
    func loadMoreIfNeeded(currentItem: ClipItem) {
        guard currentItem.id == items.last?.id else { return }
        pendingLoad = Task { [weak self] in
            await self?.loadMore()
        }
    }

    /// Appends the next page, skipping entries already loaded.
    func loadMore() async {
        guard hasMore, !isLoadingMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        let currentGeneration = generation

        do {
            let page = try await fetch(query: loadedQuery, offset: items.count, limit: pageSize)
            guard currentGeneration == generation else { return }
            let loadedIDs = Set(items.map(\.id))
            items.append(contentsOf: page.filter { !loadedIDs.contains($0.id) })
            hasMore = page.count == pageSize
        } catch {
            logger.error("Could not load more history: \(String(describing: error), privacy: .public)")
        }
    }

    private static func normalized(_ query: String) -> String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Selection

    func moveSelection(_ direction: Direction) {
        guard !items.isEmpty else { return }
        guard let selectedID, let index = items.firstIndex(where: { $0.id == selectedID }) else {
            selectedID = items.first?.id
            scrollToken += 1
            return
        }
        let newIndex: Int
        switch direction {
        case .up:
            newIndex = max(index - 1, 0)
        case .down:
            newIndex = min(index + 1, items.count - 1)
        }
        let item = items[newIndex]
        self.selectedID = item.id
        scrollToken += 1
        loadMoreIfNeeded(currentItem: item)
    }

    func activateSelection() {
        guard let selectedItem else { return }
        activate(selectedItem)
    }

    func activate(_ item: ClipItem) {
        guard !isAwaitingFreshPage else { return }
        selectedID = item.id
        onActivate?(item)
    }

    // MARK: Pin and delete

    /// Pins or unpins `item`. The selection follows it to its new position.
    func togglePin(_ item: ClipItem) async {
        selectedID = item.id
        do {
            try await store.setPinned(!item.isPinned, id: item.id)
        } catch {
            logger.error("Could not change pin: \(String(describing: error), privacy: .public)")
        }
    }

    /// Deletes `item` and selects the next row (or the previous one if it was the last).
    func delete(_ item: ClipItem) async {
        if let index = items.firstIndex(where: { $0.id == item.id }) {
            if item.id == selectedID || selectedID == nil {
                let neighbor = index + 1 < items.count ? items[index + 1] : (index > 0 ? items[index - 1] : nil)
                selectedID = neighbor?.id
            }
            items.remove(at: index)
            scrollToken += 1
        }
        do {
            try await store.delete(id: item.id)
        } catch {
            logger.error("Could not delete clip: \(String(describing: error), privacy: .public)")
        }
    }

    func togglePinSelection() async {
        guard let selectedItem else { return }
        await togglePin(selectedItem)
    }

    func deleteSelection() async {
        guard let selectedItem else { return }
        await delete(selectedItem)
    }
}
