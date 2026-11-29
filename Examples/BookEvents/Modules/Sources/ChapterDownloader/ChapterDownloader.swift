import ChapterEvents
import ChapterNetworking
import EventBus
import Foundation

public struct ChapterDownloader: Sendable {
    private let subscription: EventSubscription<ChapterDownloadRequested>
    private let publisher: any EventPublisher

    public init(subscriber: any EventSubscriber, publisher: any EventPublisher) {
        subscription = subscriber.subscribe(to: ChapterDownloadRequested.self)
        self.publisher = publisher
    }

    public func consume() async throws {
        try await subscription.consume { event in
            let chapter = try await download(event.payload)
            try publisher.publishChapterEvent(ChapterDownloaded(chapter: chapter))
        }
    }

    private func download(_ request: ChapterDownloadRequested) async throws -> ChapterDocument {
        let data = try await fetchChapterResource(request.textURL)
        try Task.checkCancellation()
        let parser = XMLParser(data: data)
        let text = ChapterTextParser()
        parser.delegate = text
        guard parser.parse(), !text.paragraphs.isEmpty else {
            throw InvalidChapter()
        }
        return ChapterDocument(
            id: request.chapterID,
            title: request.title,
            text: text.paragraphs.joined(separator: "\n\n")
        )
    }
}

private final class ChapterTextParser: NSObject, XMLParserDelegate {
    private var paragraph: String?
    private(set) var paragraphs: [String] = []

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName: String?,
        attributes: [String: String]
    ) {
        if elementName == "p", attributes["epub:type"] != "title" {
            paragraph = ""
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        paragraph?.append(string)
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
        if elementName == "p", let paragraph {
            let text = paragraph.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { paragraphs.append(text) }
            self.paragraph = nil
        }
    }
}

private struct InvalidChapter: LocalizedError {
    var errorDescription: String? { "The chapter could not be decoded." }
}
