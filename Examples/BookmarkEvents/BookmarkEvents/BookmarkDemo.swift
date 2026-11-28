import EventBus
import Observation
import os

nonisolated struct Book: Identifiable, Sendable {
    let id: String
    let title: String
    let author: String

    static let catalog = [
        Book(id: "captains-daughter", title: "The Captain’s Daughter", author: "Alexander Pushkin"),
        Book(id: "white-nights", title: "White Nights", author: "Fyodor Dostoevsky"),
        Book(id: "the-man-in-a-case", title: "The Man in a Case", author: "Anton Chekhov"),
    ]
}

nonisolated struct BookmarkChanged: Event {
    static let eventName = "bookmark.changed"

    let book: Book
    let isBookmarked: Bool
}

nonisolated enum CatalogHandling: String, CaseIterable, Identifiable, Sendable {
    case loop = "for await"
    case loopWithHandle = "for await + handle"
    case subscriptionConsume = "subscription.consume"
    case busConsume = "bus.consume"
    case observe = "bus.observe"

    var id: Self { self }

    var description: String {
        switch self {
        case .loop:
            "Read each envelope and run the handler directly in the loop."
        case .loopWithHandle:
            "Read each envelope in the loop and let EventBus instrument its handler."
        case .subscriptionConsume:
            "Register a subscription first, then process its events in the current task."
        case .busConsume:
            "Register and process events in the current task with one call."
        case .observe:
            "Register immediately and process events in a task you can cancel."
        }
    }
}

private nonisolated struct SubscriptionReadiness: EventBusObserver {
    let continuation: AsyncStream<Void>.Continuation

    func record(_ observation: EventBusObservation) {
        switch observation {
        case .subscribed:
            continuation.yield()
        case .shutdown:
            continuation.finish()
        default:
            break
        }
    }
}

@Observable
final class BookmarkDemo {
    private(set) var bookmarkedIDs: Set<Book.ID> = []
    private(set) var events: [EventEnvelope<BookmarkChanged>] = []
    private(set) var lastPublication: PublishResult?
    private(set) var readyMode: CatalogHandling?

    var pendingIDs: Set<Book.ID> { Set(pendingDeliveries.keys) }

    private var pendingDeliveries: [Book.ID: Int] = [:]
    @ObservationIgnored private var bus: EventBus?
    private let instrumentation: [EventBusInstrumentation]

    init() {
        let subsystem = "dev.eventbus.BookmarkEvents"
        let category = "EventBus"
        let logger = DefaultLogger(subsystem: subsystem, category: category, minimumLevel: .trace)
        let signposter = OSSignposter(subsystem: subsystem, category: category)
        instrumentation = [.logging(logger), .signposts(signposter)]
    }

    func listen(using mode: CatalogHandling) async {
        guard !Task.isCancelled else { return }

        let (registrations, signal) = AsyncStream<Void>.makeStream()
        let bus = EventBus(observer: SubscriptionReadiness(continuation: signal), instrumentation: instrumentation)
        self.bus?.shutdown()
        self.bus = bus
        readyMode = nil
        pendingDeliveries.removeAll()

        let journal = bus.subscribe(to: BookmarkChanged.self)

        defer {
            signal.finish()
            bus.shutdown()
            if self.bus === bus {
                self.bus = nil
                pendingDeliveries.removeAll()
                readyMode = nil
            }
        }

        async let bookmarkConsumer: Void = updateBookmarks(on: bus, using: mode)
        async let journalConsumer: Void = recordEvents(from: journal, on: bus)

        // Publishing starts once the catalog and journal are both registered.
        var iterator = registrations.makeAsyncIterator()
        guard await iterator.next() != nil, await iterator.next() != nil, self.bus === bus, !Task.isCancelled else {
            return
        }
        signal.finish()
        readyMode = mode
        _ = await (bookmarkConsumer, journalConsumer)
    }

    func toggleBookmark(for book: Book, using mode: CatalogHandling) {
        guard let bus, readyMode == mode, pendingDeliveries[book.id] == nil else { return }

        let change = BookmarkChanged(book: book, isBookmarked: !bookmarkedIDs.contains(book.id))
        let result = bus.publish(change, metadata: ["source": "catalog"])
        lastPublication = result
        if case let .accepted(report) = result, report.enqueued == 2 {
            pendingDeliveries[book.id] = report.enqueued
        }
    }

    private func updateBookmarks(on bus: EventBus, using mode: CatalogHandling) async {
        switch mode {
        case .loop, .loopWithHandle:
            let subscription = bus.subscribe(to: BookmarkChanged.self)
            defer { subscription.cancel() }
            for await envelope in subscription {
                guard !Task.isCancelled else { break }
                if mode == .loopWithHandle {
                    await subscription.handle(envelope) { event in
                        applyBookmark(event, on: bus)
                    }
                } else {
                    applyBookmark(envelope, on: bus)
                }
            }
        case .subscriptionConsume:
            let subscription = bus.subscribe(to: BookmarkChanged.self)
            await subscription.consume { envelope in
                applyBookmark(envelope, on: bus)
            }
        case .busConsume:
            await bus.consume(BookmarkChanged.self) { envelope in
                applyBookmark(envelope, on: bus)
            }
        case .observe:
            let observation = bus.observe(BookmarkChanged.self) { [weak self] envelope in
                await self?.applyBookmark(envelope, on: bus)
            }
            await withTaskCancellationHandler {
                await observation.value
            } onCancel: {
                observation.cancel()
            }
        }
    }

    private func applyBookmark(_ envelope: EventEnvelope<BookmarkChanged>, on bus: EventBus) {
        guard self.bus === bus else { return }
        let bookID = envelope.payload.book.id
        if envelope.payload.isBookmarked {
            bookmarkedIDs.insert(bookID)
        } else {
            bookmarkedIDs.remove(bookID)
        }
        finishDelivery(for: bookID)
    }

    private func recordEvents(from subscription: EventSubscription<BookmarkChanged>, on bus: EventBus) async {
        await subscription.consume { envelope in
            guard self.bus === bus else { return }
            events.insert(envelope, at: 0)
            if events.count > 12 {
                events.removeLast()
            }
            finishDelivery(for: envelope.payload.book.id)
        }
    }

    private func finishDelivery(for bookID: Book.ID) {
        if let pending = pendingDeliveries[bookID] {
            pendingDeliveries[bookID] = pending == 1 ? nil : pending - 1
        }
    }
}
