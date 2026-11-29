import EventBus
import Foundation

public struct ChapterDownloadRequested: Event {
    public static let eventName = "chapter.download.requested"
    public let chapterID: String
    public let title: String
    public let textURL: URL
    public let illustrations: [Illustration]

    public init(chapterID: String, title: String, textURL: URL, illustrations: [Illustration]) {
        self.chapterID = chapterID
        self.title = title
        self.textURL = textURL
        self.illustrations = illustrations
    }

    public struct Illustration: Sendable {
        public let url: URL
        public let caption: String

        public init(url: URL, caption: String) {
            self.url = url
            self.caption = caption
        }
    }
}

public struct ChapterDownloaded: Event {
    public static let eventName = "chapter.downloaded"
    public let chapter: ChapterDocument

    package init(chapter: ChapterDocument) {
        self.chapter = chapter
    }
}

public struct ChapterImagesDownloaded: Event {
    public static let eventName = "chapter.images.downloaded"
    public let illustrations: [DownloadedIllustration]

    package init(illustrations: [DownloadedIllustration]) {
        self.illustrations = illustrations
    }
}

public struct ChapterSaved: Event {
    public static let eventName = "chapter.saved"
    public let chapter: DownloadedChapter

    package init(chapter: DownloadedChapter) {
        self.chapter = chapter
    }
}

public struct ChapterDocument: Sendable {
    public let id: String
    public let title: String
    public let text: String

    package init(id: String, title: String, text: String) {
        self.id = id
        self.title = title
        self.text = text
    }
}

public struct DownloadedChapter: Sendable {
    public let id: String
    public let title: String
    public let text: String
    public let illustrations: [DownloadedIllustration]

    package init(id: String, title: String, text: String, illustrations: [DownloadedIllustration]) {
        self.id = id
        self.title = title
        self.text = text
        self.illustrations = illustrations
    }
}

public struct DownloadedIllustration: Sendable {
    public let caption: String
    public let bytes: Data

    package init(caption: String, bytes: Data) {
        self.caption = caption
        self.bytes = bytes
    }
}
