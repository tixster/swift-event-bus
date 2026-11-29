import ChapterEvents
import ChapterStorage
import ChapterTracing
import Foundation
import Observation

@Observable
final class ChapterDownloadDemo {
    enum Phase {
        case idle
        case downloading
        case saving
        case cancelling
        case cancelled

        var progressLabel: String? {
            switch self {
            case .idle, .cancelled: nil
            case .downloading: "Downloading chapter and images…"
            case .saving: "Saving to SwiftData…"
            case .cancelling: "Cancelling…"
            }
        }
    }

    private(set) var chapter: DownloadedChapter?
    private(set) var events: [ChapterDownloadLogEntry] = []
    private(set) var phase: Phase = .idle
    private(set) var isOpeningStore = false
    private(set) var errorMessage: String?
    @ObservationIgnored private var database: ChapterDatabase?
    @ObservationIgnored private var downloadTask: Task<Void, Never>?
    @ObservationIgnored private var publishParents: [UUID: String] = [:]
    @ObservationIgnored private var handlerDurations: [String: Duration] = [:]

    var isDownloading: Bool { phase.progressLabel != nil }
    var canCancel: Bool { phase == .downloading }

    func restore() async {
        guard database == nil, !isOpeningStore, !isDownloading else { return }
        isOpeningStore = true
        defer { isOpeningStore = false }
        do {
            let database = try await ChapterDatabase.open()
            try Task.checkCancellation()
            chapter = try await database.latest()
            self.database = database
        } catch is CancellationError {
            return
        } catch {
            errorMessage = "Database · \(error.localizedDescription)"
        }
    }

    func download() {
        guard !isDownloading, !isOpeningStore else { return }
        phase = .downloading
        errorMessage = nil
        events = []
        publishParents.removeAll()
        handlerDurations.removeAll()
        downloadTask = Task { await performDownload() }
    }

    func cancelDownload() {
        guard canCancel else { return }
        phase = .cancelling
        downloadTask?.cancel()
    }

    private func performDownload() async {
        defer {
            downloadTask = nil
            if phase != .cancelled { phase = .idle }
        }

        do {
            let database: ChapterDatabase
            if let current = self.database {
                database = current
            } else {
                database = try await ChapterDatabase.open()
                self.database = database
            }
            try Task.checkCancellation()
            chapter = try await ChapterDownloadSession(database: database).download(
                onSaving: {
                    try Task.checkCancellation()
                    guard self.phase == .downloading else { throw CancellationError() }
                    self.phase = .saving
                },
                report: { self.record($0) }
            )
        } catch {
            if Task.isCancelled || error is CancellationError {
                phase = .cancelled
            } else {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func record(_ update: ChapterJournalUpdate) {
        switch update {
        case .published(let entry):
            events.append(entry)
        case .trace(.published(let eventID, let parentSpanID)):
            publishParents[eventID] = parentSpanID
        case .trace(.handled(let spanID, let duration)):
            handlerDurations[spanID] = duration
        }

        // A request can have several handlers. The producer span identifies which one sent each result.
        for index in events.indices where events[index].duration == nil {
            if let parent = publishParents[events[index].id], let duration = handlerDurations[parent] {
                events[index].duration = duration
            }
        }
    }
}
