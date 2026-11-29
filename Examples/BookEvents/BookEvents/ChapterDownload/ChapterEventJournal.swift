import ChapterEvents
import ChapterTracing
import EventBus
import Foundation

nonisolated struct ChapterDownloadLogEntry: Identifiable, Sendable {
    let id: UUID
    let timestamp: Date
    let correlationID: UUID
    let causationID: UUID?
    let eventName: String
    let stage: String
    var duration: Duration?
}

nonisolated enum ChapterJournalUpdate: Sendable {
    case published(ChapterDownloadLogEntry)
    case trace(ChapterTraceUpdate)
}

nonisolated struct ChapterEventJournal: EventPublisher {
    let publisher: any EventPublisher
    let updates: AsyncStream<ChapterJournalUpdate>.Continuation
    private let lock = NSLock()

    init(publisher: any EventPublisher, updates: AsyncStream<ChapterJournalUpdate>.Continuation) {
        self.publisher = publisher
        self.updates = updates
    }

    func publish<E: Event>(_ envelope: EventEnvelope<E>) -> PublishResult {
        // Keep the journal in publication order even when another subscriber publishes immediately.
        lock.withLock {
            let result = publisher.publish(envelope)
            if case let .accepted(delivery) = result,
                delivery.enqueued > 0, delivery.dropped == 0, let stage = stage(for: envelope.eventName)
            {
                updates.yield(
                    .published(
                        ChapterDownloadLogEntry(
                            id: envelope.id,
                            timestamp: envelope.timestamp,
                            correlationID: envelope.correlationID,
                            causationID: envelope.causationID,
                            eventName: envelope.eventName,
                            stage: stage
                        )
                    )
                )
            }
            return result
        }
    }

    private func stage(for eventName: String) -> String? {
        switch eventName {
        case ChapterDownloadRequested.eventName: "App"
        case ChapterDownloaded.eventName: "Chapter downloader"
        case ChapterImagesDownloaded.eventName: "Image downloader"
        case ChapterSaved.eventName: "Database"
        default: nil
        }
    }
}
