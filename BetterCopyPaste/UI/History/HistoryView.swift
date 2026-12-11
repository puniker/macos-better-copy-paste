import SwiftUI

/// Panel content: search field plus the history list, or an empty / loading / error state.
struct HistoryView: View {
    @ObservedObject var viewModel: HistoryViewModel
    let thumbnails: ThumbnailCache?
    @FocusState private var isSearchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            searchField
            Divider()
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear { focusSearch() }
        .onChange(of: viewModel.focusToken) { _ in focusSearch() }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField(String(localized: "Search"), text: $viewModel.query)
                .textFieldStyle(.plain)
                .focused($isSearchFocused)
                .accessibilityLabel(Text("Search clipboard history"))
            if !viewModel.query.isEmpty {
                Button {
                    viewModel.clearQuery()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help(String(localized: "Clear search"))
                .accessibilityLabel(Text("Clear search"))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private var content: some View {
        if !viewModel.items.isEmpty {
            list
        } else if viewModel.isLoading {
            ProgressView()
                .controlSize(.small)
        } else if let errorMessage = viewModel.errorMessage {
            placeholder(
                systemImage: "exclamationmark.triangle",
                title: errorMessage,
                subtitle: String(localized: "Try again in a moment.")
            )
        } else if viewModel.isSearching {
            placeholder(
                systemImage: "magnifyingglass",
                title: String(localized: "No results"),
                subtitle: String(localized: "Try a different search.")
            )
        } else {
            placeholder(
                systemImage: "doc.on.clipboard",
                title: String(localized: "No clipboard history yet"),
                subtitle: String(localized: "Copy text or an image and it will show up here.")
            )
        }
    }

    private var list: some View {
        ScrollViewReader { proxy in
            List(selection: $viewModel.selectedID) {
                ForEach(viewModel.items) { item in
                    HistoryRow(
                        item: item,
                        referenceDate: viewModel.referenceDate,
                        thumbnails: thumbnails,
                        onTogglePin: { Task { await viewModel.togglePin(item) } },
                        onDelete: { Task { await viewModel.delete(item) } }
                    )
                    .contentShape(Rectangle())
                    .onTapGesture { viewModel.activate(item) }
                    .onAppear { viewModel.loadMoreIfNeeded(currentItem: item) }
                    .tag(item.id)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .onChange(of: viewModel.scrollToken) { _ in
                guard let selectedID = viewModel.selectedID else { return }
                proxy.scrollTo(selectedID)
            }
        }
    }

    private func focusSearch() {
        // Deferred so the panel is already key when focus is requested.
        DispatchQueue.main.async {
            isSearchFocused = true
        }
    }

    private func placeholder(systemImage: String, title: String, subtitle: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(.system(size: 28))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(title)
                .font(.headline)
            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .padding()
    }
}
