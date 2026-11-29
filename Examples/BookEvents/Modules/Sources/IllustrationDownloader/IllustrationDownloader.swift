import ChapterEvents
import ChapterNetworking
import EventBus
import Foundation
import ImageIO

public struct IllustrationDownloader: Sendable {
    private let subscription: EventSubscription<ChapterDownloadRequested>
    private let publisher: any EventPublisher

    public init(subscriber: any EventSubscriber, publisher: any EventPublisher) {
        subscription = subscriber.subscribe(to: ChapterDownloadRequested.self)
        self.publisher = publisher
    }

    public func consume() async throws {
        try await subscription.consume { event in
            let images = try await download(event.payload.illustrations)
            try publisher.publishChapterEvent(ChapterImagesDownloaded(illustrations: images))
        }
    }

    private func download(
        _ illustrations: [ChapterDownloadRequested.Illustration]
    ) async throws
        -> [DownloadedIllustration]
    {
        try await withThrowingTaskGroup(of: (Int, DownloadedIllustration).self) { group in
            for (index, illustration) in illustrations.enumerated() {
                group.addTask {
                    let bytes = try await fetchChapterResource(illustration.url)
                    try Task.checkCancellation()
                    guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
                        CGImageSourceCreateImageAtIndex(source, 0, nil) != nil
                    else {
                        throw InvalidIllustration(resource: illustration.url.lastPathComponent)
                    }
                    return (index, DownloadedIllustration(caption: illustration.caption, bytes: bytes))
                }
            }
            var downloaded: [(Int, DownloadedIllustration)] = []
            for try await illustration in group {
                downloaded.append(illustration)
            }
            return downloaded.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }
}

private struct InvalidIllustration: LocalizedError {
    let resource: String
    var errorDescription: String? { "\(resource) could not be decoded as an image." }
}
