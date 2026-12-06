# Book Events

Open [BookEvents.xcodeproj](BookEvents.xcodeproj), select the `BookEvents` scheme, and run on My Mac or an iOS simulator. Use Xcode 27 or later, with macOS 14+ or iOS 17+ as the deployment target.

## Bookmarks

Toggle a bookmark to publish `bookmark.changed`. One subscriber updates the catalog and another records the event in the journal. Use **Handling** to switch the catalog between the five consumption styles. Each journal entry shows the publication date and time, including milliseconds.

To see what `handle` instruments, record the app with Instruments and filter the `dev.eventbus.BookEvents` subsystem and `EventBus` category. Toggle a bookmark in **for await** mode, then switch to **for await + handle** and toggle again. Both actions enqueue two deliveries. The journal uses `consume` in both modes, so expect one `EventBus.handle` interval for the first action and two for the second.

## Chapter Download

Open **Chapter Download** and choose **Download Chapter**. The app fetches chapter I of *Alice’s Adventures in Wonderland* and two sample images over HTTPS. The chapter and illustration modules start from the same event, and the illustration module runs both image requests concurrently.

| Publisher | Event | Subscriber |
| --- | --- | --- |
| App | `chapter.download.requested` | `ChapterDownloader` fetches the chapter while `IllustrationDownloader` fetches the images. |
| `ChapterDownloader` | `chapter.downloaded` | `ChapterStorage` receives the text. |
| `IllustrationDownloader` | `chapter.images.downloaded` | `ChapterStorage` receives the image data. |
| `ChapterStorage` | `chapter.saved` | The app displays the saved chapter and illustrations. |

The [local Swift package](Modules/Package.swift) defines separate Swift targets for the three subscribers. [ChapterDownloadSession](BookEvents/ChapterDownload/ChapterDownloadSession.swift) creates a fresh request envelope for each attempt on a shared EventBus. Before publishing it, the session registers every subscription with `subscribe(to:correlationID:)` using the request's ID and passes the typed subscriptions to the modules. Results from other attempts stay out of those buffers. `ChapterStorage` saves the text and images in one SwiftData transaction once it receives both for that attempt.

**Event flow** shows what happened, what started each step, and the envelope's timestamp in the device's locale and time zone. **Chapter saved** names the result that triggered saving once both parts were ready. Expand **Trace details** for selectable UUIDs and the shared correlation ID. EventBus's `.tracing` instrumentation records an `event.consume` span around each handler. [ChapterTracing](Modules/Sources/ChapterTracing/ChapterTracing.swift) matches each new event's publish span to its parent handler span to show the handler's duration.

Choose **Cancel Download** to cancel the in-flight requests and discard any text or images already fetched by that attempt. The download uses an ephemeral URL session with caching disabled, and partial results live in memory until both branches finish. Once the app begins saving, the button disappears and SwiftData finishes the transaction before the storage module publishes `chapter.saved`.

Quit and reopen the app, then return to **Chapter Download** to read the saved chapter. **Download Again** updates the same chapter entry. A cancelled or failed attempt leaves the previously saved copy available.

### Check cancellation with an existing saved chapter

1. Download the chapter and wait for `chapter.saved` in **Event flow**.
2. Choose **Download Again**, then choose **Cancel Download** while the button is visible.
3. Check the current attempt's event flow for the request and any results that arrived before cancellation. It ends without `chapter.saved`.
4. Relaunch the app and open **Chapter Download**. The chapter saved in step 1 is still available.

Filter Console or Instruments by subsystem `dev.eventbus.BookEvents` and category `EventBus` to see EventBus logs or signposts.

### Content sources

- Chapter text by Lewis Carroll. [Standard Ebooks edition](https://standardebooks.org/ebooks/lewis-carroll/alices-adventures-in-wonderland/john-tenniel)
- *Rabbit in grass* by Albh, CC BY-SA 4.0. [Photo and license](https://commons.wikimedia.org/wiki/File:Rabbit_in_grass.jpg)
- *Woodland path* by 二 盧, CC0 1.0. [Photo and license](https://commons.wikimedia.org/wiki/File:Woodland_path.jpg)
