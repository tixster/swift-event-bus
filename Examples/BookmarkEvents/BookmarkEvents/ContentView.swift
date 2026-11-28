import EventBus
import SwiftUI

struct ContentView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var demo = BookmarkDemo()
    @State private var mode: CatalogHandling = .loopWithHandle

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header
                    if let publication = demo.lastPublication {
                        DeliverySummary(publication: publication)
                    }
                    if geometry.size.width >= 780 && !dynamicTypeSize.isAccessibilitySize {
                        HStack(alignment: .top, spacing: 20) {
                            catalog
                            journal
                        }
                    } else {
                        VStack(spacing: 20) {
                            catalog
                            journal
                        }
                    }
                }
                .padding()
                .frame(maxWidth: 1000)
                .frame(maxWidth: .infinity)
            }
        }
        .background(pageBackground.ignoresSafeArea())
        .tint(.indigo)
        .task(id: mode) { [mode] in await demo.listen(using: mode) }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Bookmarks")
                .font(.largeTitle.bold())
                .accessibilityAddTraits(.isHeader)
            Text("Select a book to toggle its bookmark and see the event in the journal.")
                .foregroundStyle(.secondary)
        }
    }

    private var catalog: some View {
        CatalogPanel(
            books: Book.catalog,
            bookmarkedIDs: demo.bookmarkedIDs,
            pendingIDs: demo.pendingIDs,
            isListening: demo.readyMode == mode,
            mode: $mode,
            toggle: { demo.toggleBookmark(for: $0, using: mode) }
        )
    }

    private var journal: some View {
        JournalPanel(events: demo.events)
    }

    private var pageBackground: Color {
        #if os(macOS)
            Color(nsColor: .windowBackgroundColor)
        #else
            Color(uiColor: .systemGroupedBackground)
        #endif
    }
}

private struct CatalogPanel: View {
    let books: [Book]
    let bookmarkedIDs: Set<Book.ID>
    let pendingIDs: Set<Book.ID>
    let isListening: Bool
    @Binding var mode: CatalogHandling
    let toggle: @MainActor (Book) -> Void

    var body: some View {
        Panel("Catalog") {
            Picker("Handling", selection: $mode) {
                ForEach(CatalogHandling.allCases) { choice in
                    Text(choice.rawValue).tag(choice)
                }
            }
            .pickerStyle(.menu)
            .disabled(!pendingIDs.isEmpty)
            .accessibilityIdentifier("catalog-handling")
            Text(mode.description)
                .font(.footnote)
                .foregroundStyle(.secondary)

            VStack(spacing: 0) {
                ForEach(books) { book in
                    let bookmarked = bookmarkedIDs.contains(book.id)
                    Button {
                        toggle(book)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(book.title)
                                    .font(.headline)
                                Text(book.author)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: bookmarked ? "bookmark.fill" : "bookmark")
                                .foregroundStyle(bookmarked ? Color.indigo : Color.secondary)
                                .accessibilityHidden(true)
                        }
                        .frame(minHeight: 44)
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!isListening || pendingIDs.contains(book.id))
                    .accessibilityLabel(Text("\(book.title), \(book.author)"))
                    .accessibilityValue(bookmarked ? "Bookmarked" : "Not bookmarked")
                    .accessibilityHint(bookmarked ? "Removes the bookmark" : "Adds a bookmark")
                    .accessibilityIdentifier("bookmark-\(book.id)")

                    if book.id != books.last?.id {
                        Divider()
                    }
                }
            }
        }
    }
}

private struct JournalPanel: View {
    let events: [EventEnvelope<BookmarkChanged>]

    var body: some View {
        Panel("Event journal") {
            if events.isEmpty {
                Label("No bookmark changes yet", systemImage: "clock")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(events, id: \.id) { event in
                    VStack(alignment: .leading, spacing: 4) {
                        Label(
                            event.payload.isBookmarked ? "Bookmark added" : "Bookmark removed",
                            systemImage: event.payload.isBookmarked ? "bookmark.fill" : "bookmark"
                        )
                        .font(.subheadline.weight(.semibold))
                        Text(event.payload.book.title)
                        Text(event.timestamp, style: .time)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .accessibilityIdentifier("event-journal")
    }
}

private struct DeliverySummary: View {
    let publication: PublishResult

    var body: some View {
        Panel("Latest publication") {
            Text(BookmarkChanged.eventName)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
            switch publication {
            case let .accepted(report):
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 125), alignment: .leading)]) {
                    metric("Subscribers", report.subscribers)
                    metric("Enqueued", report.enqueued)
                    metric("Dropped", report.dropped)
                    metric("Terminated", report.terminated)
                }
            case .duplicate:
                Text("The event was already accepted.")
            case .closed:
                Text("The event bus is closed.")
            }
        }
    }

    private func metric(_ title: LocalizedStringKey, _ count: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(count, format: .number)
                .font(.title2.monospacedDigit().weight(.semibold))
        }
        .accessibilityElement(children: .combine)
    }
}

private struct Panel<Content: View>: View {
    let title: LocalizedStringKey
    let content: Content

    init(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.title3.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            content
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(panelBackground, in: RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(Color.primary.opacity(0.08))
                .allowsHitTesting(false)
        }
    }

    private var panelBackground: Color {
        #if os(macOS)
            Color(nsColor: .controlBackgroundColor)
        #else
            Color(uiColor: .secondarySystemGroupedBackground)
        #endif
    }
}
