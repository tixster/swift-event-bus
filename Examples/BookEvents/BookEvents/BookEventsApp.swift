import SwiftUI

@main
struct BookEventsApp: App {
    var body: some Scene {
        WindowGroup("Book Events") {
            #if os(macOS)
                BookEventsView()
                    .frame(minWidth: 440, minHeight: 500)
            #else
                BookEventsView()
            #endif
        }
        #if os(macOS)
            .defaultSize(width: 900, height: 640)
        #endif
    }
}

private struct BookEventsView: View {
    @State private var downloads = ChapterDownloadDemo()

    var body: some View {
        TabView {
            BookmarksView()
                .tabItem { Label("Bookmarks", systemImage: "bookmark") }
            ChapterDownloadsView(demo: downloads)
                .tabItem { Label("Chapter Download", systemImage: "square.and.arrow.down") }
        }
    }
}
