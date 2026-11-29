import ChapterEvents
import SwiftUI

#if os(macOS)
    import AppKit
#else
    import UIKit
#endif

struct ChapterDownloadsView: View {
    let demo: ChapterDownloadDemo

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Chapter Download")
                    .font(.largeTitle.bold())
                    .accessibilityAddTraits(.isHeader)

                Panel("Alice’s Adventures in Wonderland") {
                    Text("Chapter I · Down the Rabbit-Hole")
                        .foregroundStyle(.secondary)
                    Button(action: demo.download) {
                        Label(demo.chapter == nil ? "Download Chapter" : "Download Again", systemImage: "arrow.down")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(demo.isDownloading || demo.isOpeningStore)
                    .accessibilityIdentifier("download-chapter")
                    if demo.canCancel {
                        Button("Cancel Download", role: .cancel, action: demo.cancelDownload)
                            .accessibilityIdentifier("cancel-chapter-download")
                    }
                    if demo.isOpeningStore {
                        ProgressView("Opening database…")
                    } else if let label = demo.phase.progressLabel {
                        ProgressView(label)
                    }
                    if let error = demo.errorMessage {
                        Label(error, systemImage: "exclamationmark.circle")
                    }
                }

                if !demo.events.isEmpty || demo.phase == .cancelled {
                    ChapterEventFlow(events: demo.events, wasCancelled: demo.phase == .cancelled)
                }
                if let chapter = demo.chapter {
                    SavedChapterPanel(chapter: chapter)
                }
            }
            .padding()
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .tint(.indigo)
        .task { await demo.restore() }
    }
}

private struct ChapterEventFlow: View {
    let events: [ChapterDownloadLogEntry]
    let wasCancelled: Bool

    var body: some View {
        Panel("Event flow") {
            ForEach(events) { event in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: symbol(for: event))
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(event.stage)
                            .font(.subheadline.weight(.semibold))
                        Text(event.eventName)
                            .font(.footnote.monospaced())
                            .foregroundStyle(.secondary)
                        EventTimestamp(date: event.timestamp)
                    }
                    Spacer(minLength: 8)
                    if let duration = event.duration {
                        Text(milliseconds(duration))
                            .font(.footnote.monospacedDigit())
                    }
                }
                .accessibilityElement(children: .combine)
            }

            if wasCancelled {
                Label("Download cancelled. Downloaded data discarded.", systemImage: "xmark.circle")
                    .font(.subheadline)
            }

            if let correlation = events.first?.correlationID {
                DisclosureGroup("Event IDs") {
                    identifier("Correlation ID", value: correlation.uuidString)
                    ForEach(events) { event in
                        identifier(event.eventName, value: event.id.uuidString)
                        if let causation = event.causationID {
                            identifier("Caused by", value: causation.uuidString)
                        }
                    }
                }
            }
        }
    }

    private func symbol(for event: ChapterDownloadLogEntry) -> String {
        switch event.eventName {
        case ChapterDownloadRequested.eventName: "circle.fill"
        case ChapterSaved.eventName: "arrow.triangle.merge"
        default: "arrow.triangle.branch"
        }
    }

    private func identifier(_ label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption.weight(.semibold))
            Text(value)
                .font(.caption.monospaced())
                .textSelection(.enabled)
        }
        .padding(.vertical, 4)
    }

    private func milliseconds(_ duration: Duration) -> String {
        let parts = duration.components
        let value = Double(parts.seconds) * 1_000 + Double(parts.attoseconds) / 1e15
        return "\(value.formatted(.number.precision(.fractionLength(1)))) ms"
    }
}

private struct SavedChapterPanel: View {
    let chapter: DownloadedChapter

    var body: some View {
        Panel("Saved chapter") {
            Label(
                "Saved to SwiftData · \(chapter.illustrations.count) images",
                systemImage: "checkmark.circle"
            )
            .foregroundStyle(.secondary)
            Text(chapter.title)
                .font(.headline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), alignment: .top)], alignment: .leading) {
                ForEach(Array(chapter.illustrations.enumerated()), id: \.offset) { _, illustration in
                    VStack(alignment: .leading, spacing: 6) {
                        image(illustration.bytes)
                        Text(illustration.caption)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            DisclosureGroup("Read Chapter") {
                Text(chapter.text)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 8)
            }
        }
        .accessibilityIdentifier("saved-chapter")
    }

    @ViewBuilder
    private func image(_ data: Data) -> some View {
        #if os(macOS)
            if let image = NSImage(data: data) {
                thumbnail(Image(nsImage: image))
            }
        #else
            if let image = UIImage(data: data) {
                thumbnail(Image(uiImage: image))
            }
        #endif
    }

    private func thumbnail(_ image: Image) -> some View {
        image.resizable()
            .scaledToFit()
            .frame(maxHeight: 160)
            .clipShape(.rect(cornerRadius: 8))
            .accessibilityHidden(true)
    }
}
