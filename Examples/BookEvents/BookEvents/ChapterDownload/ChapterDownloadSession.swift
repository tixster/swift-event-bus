import ChapterDownloader
import ChapterEvents
import ChapterStorage
import ChapterTracing
import EventBus
import Foundation
import IllustrationDownloader
import os

nonisolated struct ChapterDownloadSession {
    typealias Report = @MainActor @Sendable (ChapterJournalUpdate) -> Void
    typealias OnSaving = @MainActor @Sendable () throws -> Void

    let database: ChapterDatabase

    func download(onSaving: @escaping OnSaving, report: @escaping Report) async throws -> DownloadedChapter {
        let (updates, continuation) = AsyncStream<ChapterJournalUpdate>.makeStream()
        let publisher = ChapterEventJournal(publisher: Self.bus, updates: continuation)

        async let journal: Void = reportUpdates(updates, report: report)
        let result: Result<DownloadedChapter, any Error>
        do {
            let downloaded = try await withChapterTracing(
                onSpanEnded: { span in
                    continuation.yield(.trace(span))
                },
                operation: {
                    try await run(publisher: publisher, onSaving: onSaving)
                }
            )
            result = .success(downloaded)
        } catch {
            result = .failure(error)
        }
        continuation.finish()
        await journal
        return try result.get()
    }

    private func reportUpdates(_ updates: AsyncStream<ChapterJournalUpdate>, report: Report) async {
        for await update in updates {
            await report(update)
        }
    }

    private func run(
        publisher: any EventPublisher,
        onSaving: @escaping OnSaving
    ) async throws -> DownloadedChapter {
        let request = EventEnvelope(correlationID: nil, causationID: nil, payload: Self.request)
        let correlationID = request.correlationID
        let bus = Self.bus
        let chapter = ChapterDownloader(
            subscription: bus.subscribe(to: ChapterDownloadRequested.self, correlationID: correlationID),
            publisher: publisher
        )
        let images = IllustrationDownloader(
            subscription: bus.subscribe(to: ChapterDownloadRequested.self, correlationID: correlationID),
            publisher: publisher
        )
        let storage = ChapterStorage(
            database: database,
            chapters: bus.subscribe(to: ChapterDownloaded.self, correlationID: correlationID),
            illustrations: bus.subscribe(to: ChapterImagesDownloaded.self, correlationID: correlationID),
            publisher: publisher,
            onSaving: onSaving
        )
        let saved = bus.subscribe(to: ChapterSaved.self, correlationID: correlationID)

        return try await withThrowingTaskGroup(of: DownloadedChapter?.self) { group in
            group.addTask {
                try await chapter.consume()
                return nil
            }
            group.addTask {
                try await images.consume()
                return nil
            }
            group.addTask {
                try await storage.consume()
                return nil
            }
            group.addTask {
                try await saved.next()?.payload.chapter
            }
            defer { group.cancelAll() }

            try Task.checkCancellation()
            guard case let .accepted(delivery) = publisher.publish(request),
                delivery.enqueued == 2, delivery.dropped == 0
            else {
                throw ChapterSessionError.requestNotDelivered
            }
            if let result = try await group.next(), let chapter = result {
                return chapter
            }
            try Task.checkCancellation()
            throw ChapterSessionError.noSavedChapter
        }
    }
}

private extension ChapterDownloadSession {
    nonisolated static let bus: EventBus = {
        let logger = DefaultLogger(subsystem: "dev.eventbus.BookEvents", category: "EventBus", minimumLevel: .trace)
        let signposter = OSSignposter(subsystem: "dev.eventbus.BookEvents", category: "EventBus")
        return EventBus(instrumentation: [.logging(logger), .signposts(signposter), .tracing])
    }()

    nonisolated static let request = ChapterDownloadRequested(
        chapterID: "alice-chapter-1",
        title: "Down the Rabbit-Hole",
        textURL: URL(
            string:
                "https://raw.githubusercontent.com/standardebooks/lewis-carroll_alices-adventures-in-wonderland/master/src/epub/text/chapter-1.xhtml"
        )!,
        illustrations: [
            .init(
                url: URL(string: "https://upload.wikimedia.org/wikipedia/commons/4/4e/Rabbit_in_grass.jpg")!,
                caption: "Rabbit in grass · Albh"
            ),
            .init(
                url: URL(
                    string:
                        "https://thumb.wikimedia.org/wikipedia/commons/thumb/3/37/Woodland_path.jpg/960px-Woodland_path.jpg"
                )!,
                caption: "Woodland path · 二 盧"
            ),
        ]
    )
}

private nonisolated enum ChapterSessionError: LocalizedError {
    case requestNotDelivered
    case noSavedChapter

    var errorDescription: String? {
        switch self {
        case .requestNotDelivered: "\(ChapterDownloadRequested.eventName) could not be delivered."
        case .noSavedChapter: "EventBus · The download ended without a saved chapter."
        }
    }
}
