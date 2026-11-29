# Book Events

Open [BookEvents.xcodeproj](BookEvents.xcodeproj), select the `BookEvents` scheme, and run on My Mac or an iOS simulator. Use Xcode 27 or later, with macOS 14+ or iOS 17+ as the deployment target.

## Bookmarks

Toggle a bookmark to publish `bookmark.changed`. One subscriber updates the catalog and another records the event in the journal. Use **Handling** to switch the catalog between the five consumption styles. Each journal entry shows the publication date and time, including milliseconds.

## Chapter Download

Open **Chapter Download** and choose **Download Chapter**. The app fetches chapter I of *Alice’s Adventures in Wonderland* and two sample images over HTTPS. The chapter and illustration modules start from the same event, and the illustration module runs both image requests concurrently.

| Publisher | Event | Subscriber |
| --- | --- | --- |
| App | `chapter.download.requested` | `ChapterDownloader` fetches the chapter while `IllustrationDownloader` fetches the images. |
| `ChapterDownloader` | `chapter.downloaded` | `ChapterStorage` receives the text. |
| `IllustrationDownloader` | `chapter.images.downloaded` | `ChapterStorage` receives the image data. |
| `ChapterStorage` | `chapter.saved` | The app displays the saved chapter and illustrations. |

The [local Swift package](Modules/Package.swift) defines separate Swift targets for the three subscribers. Each target owns its typed subscriptions. Their shared interface is the event types in [ChapterEvents](Modules/Sources/ChapterEvents) and the injected EventBus publisher and subscriber. [ChapterDownloadSession](BookEvents/ChapterDownload/ChapterDownloadSession.swift) registers subscriptions before publishing the request and manages their lifetime. `ChapterStorage` groups the results by the envelope's `correlationID` and saves the chapter and its images in one SwiftData transaction once both are available.

**Event flow** displays the envelope's timestamp in the device's locale and time zone, including milliseconds. EventBus's `.tracing` instrumentation records an `event.consume` span around each handler. [ChapterTracing](Modules/Sources/ChapterTracing/ChapterTracing.swift) matches a produced event's publish span to its parent handler span and shows the handler's duration. This identifies the right span even when both downloaders handle the same request. Expand **Event IDs** to see both downloads point to the request via `causationID`. `chapter.saved` points to the result that completed the pair.

Choose **Cancel Download** to cancel the in-flight requests and discard any text or images already fetched by that attempt. The download uses an ephemeral URL session with caching disabled, and partial results live in memory until both branches finish. Once the app begins saving, the button disappears and SwiftData finishes the transaction before the storage module publishes `chapter.saved`.

Quit and reopen the app, then return to **Chapter Download** to read the saved chapter. **Download Again** updates the same chapter entry. A cancelled or failed attempt leaves the previously saved copy available.

Filter Console or Instruments by subsystem `dev.eventbus.BookEvents` and category `EventBus` to see EventBus logs or signposts.

### Content sources

- Chapter text by Lewis Carroll. [Standard Ebooks edition](https://standardebooks.org/ebooks/lewis-carroll/alices-adventures-in-wonderland/john-tenniel)
- *Rabbit in grass* by Albh, CC BY-SA 4.0. [Photo and license](https://commons.wikimedia.org/wiki/File:Rabbit_in_grass.jpg)
- *Woodland path* by 二 盧, CC0 1.0. [Photo and license](https://commons.wikimedia.org/wiki/File:Woodland_path.jpg)
