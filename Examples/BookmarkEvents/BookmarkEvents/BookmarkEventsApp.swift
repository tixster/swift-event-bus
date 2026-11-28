import SwiftUI

@main
struct BookmarkEventsApp: App {
    var body: some Scene {
        WindowGroup("Bookmark Events") {
            #if os(macOS)
                ContentView()
                    .frame(minWidth: 440, minHeight: 500)
            #else
                ContentView()
            #endif
        }
        #if os(macOS)
            .defaultSize(width: 900, height: 640)
        #endif
    }
}
