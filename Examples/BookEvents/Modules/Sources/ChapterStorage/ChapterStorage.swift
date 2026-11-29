import ChapterEvents
import EventBus
import Foundation

public struct ChapterStorage: Sendable {
    private let database: ChapterDatabase
    private let chapters: EventSubscription<ChapterDownloaded>
    private let illustrations: EventSubscription<ChapterImagesDownloaded>
    private let publisher: any EventPublisher
    private let onSaving: @MainActor @Sendable () throws -> Void

    public init(
        database: ChapterDatabase,
        subscriber: any EventSubscriber,
        publisher: any EventPublisher,
        onSaving: @escaping @MainActor @Sendable () throws -> Void
    ) {
        self.database = database
        chapters = subscriber.subscribe(to: ChapterDownloaded.self)
        illustrations = subscriber.subscribe(to: ChapterImagesDownloaded.self)
        self.publisher = publisher
        self.onSaving = onSaving
    }

    public func consume() async throws {
        // Pending results belong to this consumer lifetime and are discarded when it ends.
        let downloads = ChapterAssembly()
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask {
                try await chapters.consume { event in
                    try await saveIfReady(.text(event.payload.chapter), event.correlationID, in: downloads)
                }
            }
            group.addTask {
                try await illustrations.consume { event in
                    try await saveIfReady(.images(event.payload.illustrations), event.correlationID, in: downloads)
                }
            }
            while try await group.next() != nil {}
        }
    }

    private func saveIfReady(_ part: ChapterPart, _ correlationID: UUID, in downloads: ChapterAssembly) async throws {
        guard let chapter = await downloads.receive(part, correlationID: correlationID) else { return }
        try await onSaving()
        try await database.save(chapter)
        try publisher.publishChapterEvent(ChapterSaved(chapter: chapter))
    }
}

private enum ChapterPart: Sendable {
    case text(ChapterDocument)
    case images([DownloadedIllustration])
}

private actor ChapterAssembly {
    private struct PendingChapter {
        var text: ChapterDocument?
        var illustrations: [DownloadedIllustration]?
    }

    private var pending: [UUID: PendingChapter] = [:]

    func receive(_ part: ChapterPart, correlationID: UUID) -> DownloadedChapter? {
        var entry = pending[correlationID, default: PendingChapter()]
        switch part {
        case .text(let text): entry.text = text
        case .images(let illustrations): entry.illustrations = illustrations
        }

        guard let text = entry.text, let illustrations = entry.illustrations else {
            pending[correlationID] = entry
            return nil
        }

        pending.removeValue(forKey: correlationID)
        return DownloadedChapter(id: text.id, title: text.title, text: text.text, illustrations: illustrations)
    }
}
