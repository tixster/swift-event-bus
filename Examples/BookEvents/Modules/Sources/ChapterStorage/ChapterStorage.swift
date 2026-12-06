import ChapterEvents
import EventBus

public struct ChapterStorage: Sendable {
    private let database: ChapterDatabase
    private let chapters: EventSubscription<ChapterDownloaded>
    private let illustrations: EventSubscription<ChapterImagesDownloaded>
    private let publisher: any EventPublisher
    private let onSaving: @MainActor @Sendable () throws -> Void

    public init(
        database: ChapterDatabase,
        chapters: EventSubscription<ChapterDownloaded>,
        illustrations: EventSubscription<ChapterImagesDownloaded>,
        publisher: any EventPublisher,
        onSaving: @escaping @MainActor @Sendable () throws -> Void
    ) {
        self.database = database
        self.chapters = chapters
        self.illustrations = illustrations
        self.publisher = publisher
        self.onSaving = onSaving
    }

    public func consume() async throws {
        // Pending results belong to this consumer lifetime and are discarded when it ends.
        let downloads = ChapterAssembly()
        try await withThrowingDiscardingTaskGroup { group in
            group.addTask {
                try await chapters.consume { event in
                    try await saveIfReady(.text(event.payload.chapter), in: downloads)
                }
            }
            group.addTask {
                try await illustrations.consume { event in
                    try await saveIfReady(.images(event.payload.illustrations), in: downloads)
                }
            }
        }
    }

    private func saveIfReady(_ part: ChapterPart, in downloads: ChapterAssembly) async throws {
        guard let chapter = await downloads.receive(part) else { return }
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
    private var text: ChapterDocument?
    private var illustrations: [DownloadedIllustration]?

    func receive(_ part: ChapterPart) -> DownloadedChapter? {
        switch part {
        case .text(let text): self.text = text
        case .images(let illustrations): self.illustrations = illustrations
        }

        guard let text, let illustrations else { return nil }
        self.text = nil
        self.illustrations = nil
        return DownloadedChapter(id: text.id, title: text.title, text: text.text, illustrations: illustrations)
    }
}
