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
                let cause = events.first { $0.id == event.causationID }
                ChapterEventRow(event: event, cause: cause)
            }

            if wasCancelled {
                Label("Download cancelled. Downloaded data discarded.", systemImage: "xmark.circle")
                    .font(.subheadline)
            }

            if let correlation = events.first?.correlationID {
                Divider()
                DisclosureGroup("Trace details") {
                    ChapterTraceIdentifiers(correlationID: correlation, events: events)
                        .padding(.top, 10)
                }
            }
        }
    }
}

private struct ChapterEventRow: View {
    let event: ChapterDownloadLogEntry
    let cause: ChapterDownloadLogEntry?

    @Environment(\.locale) private var locale
    @ScaledMetric(relativeTo: .subheadline) private var iconSize = 32.0

    var body: some View {
        let presentation = event.presentation
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: presentation.symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.tint)
                .frame(width: iconSize, height: iconSize)
                .background(.quaternary, in: .rect(cornerRadius: 8))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text(presentation.title)
                    .font(.headline)
                if let cause {
                    relationship(to: cause)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Text(event.eventName)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        EventTimestamp(date: event.timestamp)
                        if let duration = event.duration {
                            Text("·").accessibilityHidden(true)
                            handlingTime(duration)
                        }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        EventTimestamp(date: event.timestamp)
                        if let duration = event.duration {
                            handlingTime(duration)
                        }
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func relationship(to cause: ChapterDownloadLogEntry) -> Text {
        let title = Text(cause.presentation.title).fontWeight(.semibold)
        if event.eventName == ChapterSaved.eventName {
            return Text("Save triggered by \(title)")
        }
        if cause.eventName == ChapterDownloadRequested.eventName {
            return Text("Started by the download request")
        }
        return Text("Triggered by \(title)")
    }

    private func handlingTime(_ duration: Duration) -> some View {
        let parts = duration.components
        let value = Double(parts.seconds) * 1_000 + Double(parts.attoseconds) / 1e15
        let milliseconds = value.formatted(.number.precision(.fractionLength(1)).locale(locale))
        return Text("Handler \(milliseconds) ms")
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
    }
}

private struct ChapterTraceIdentifiers: View {
    let correlationID: UUID
    let events: [ChapterDownloadLogEntry]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            let matchesRequest = events.contains {
                $0.eventName == ChapterDownloadRequested.eventName && $0.id == correlationID
            }
            identifier(matchesRequest ? "Correlation ID (also the request ID)" : "Correlation ID", value: correlationID)
            ForEach(events.filter { $0.id != correlationID }) { event in
                identifier(event.presentation.title, value: event.id)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func identifier(_ label: String, value: UUID) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption.weight(.semibold))
            Text(value.uuidString)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
    }
}

private extension ChapterDownloadLogEntry {
    var presentation: (title: String, symbol: String) {
        switch eventName {
        case ChapterDownloadRequested.eventName: ("Download requested", "arrow.down.circle")
        case ChapterDownloaded.eventName: ("Text downloaded", "doc.text")
        case ChapterImagesDownloaded.eventName: ("Illustrations downloaded", "photo.on.rectangle")
        case ChapterSaved.eventName: ("Chapter saved", "checkmark.circle")
        default: (stage, "circle")
        }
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
