import ChapterEvents
import Foundation
import SwiftData

@Model
final class StoredChapter {
    @Attribute(.unique) var chapterID: String
    var title: String
    var text: String
    var savedAt: Date
    @Relationship(deleteRule: .cascade, inverse: \StoredIllustration.chapter) var illustrations: [StoredIllustration] =
        []

    init(chapterID: String, title: String, text: String) {
        self.chapterID = chapterID
        self.title = title
        self.text = text
        savedAt = .now
    }
}

@Model
final class StoredIllustration {
    var index: Int
    var caption: String
    var bytes: Data
    var chapter: StoredChapter?

    init(index: Int, caption: String, bytes: Data) {
        self.index = index
        self.caption = caption
        self.bytes = bytes
    }
}

@ModelActor
public actor ChapterDatabase {
    @concurrent public static func open() async throws -> ChapterDatabase {
        let schema = Schema([StoredChapter.self, StoredIllustration.self])
        let configuration = ModelConfiguration("BookDownloads", schema: schema, cloudKitDatabase: .none)
        return try ChapterDatabase(modelContainer: ModelContainer(for: schema, configurations: configuration))
    }

    func save(_ chapter: DownloadedChapter) throws {
        try Task.checkCancellation()
        let chapterID = chapter.id
        let descriptor = FetchDescriptor<StoredChapter>(predicate: #Predicate { $0.chapterID == chapterID })
        let stored: StoredChapter
        if let existing = try modelContext.fetch(descriptor).first {
            stored = existing
            let previous = stored.illustrations
            stored.illustrations = []
            for illustration in previous {
                modelContext.delete(illustration)
            }
        } else {
            stored = StoredChapter(chapterID: chapterID, title: chapter.title, text: chapter.text)
            modelContext.insert(stored)
        }
        stored.title = chapter.title
        stored.text = chapter.text
        stored.savedAt = .now
        stored.illustrations = chapter.illustrations.enumerated().map { index, illustration in
            let image = StoredIllustration(index: index, caption: illustration.caption, bytes: illustration.bytes)
            modelContext.insert(image)
            return image
        }
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            throw error
        }
    }

    public func latest() throws -> DownloadedChapter? {
        var descriptor = FetchDescriptor<StoredChapter>(sortBy: [SortDescriptor(\.savedAt, order: .reverse)])
        descriptor.fetchLimit = 1
        guard let chapter = try modelContext.fetch(descriptor).first else { return nil }
        let illustrations = chapter.illustrations.sorted { $0.index < $1.index }.map {
            DownloadedIllustration(caption: $0.caption, bytes: $0.bytes)
        }
        return DownloadedChapter(
            id: chapter.chapterID,
            title: chapter.title,
            text: chapter.text,
            illustrations: illustrations
        )
    }
}
