#if canImport(Darwin) && canImport(os)

import os

public struct DarwinLogger: EventLogger {

    private let logger: os.Logger

    private let minimumLevel: LogLevel

    public init(
        subsystem: String = "swift-event-bus",
        category: String = "EventBus",
        minimumLevel: LogLevel = .debug
    ) {
        logger = os.Logger(
            subsystem: subsystem,
            category: category
        )

        self.minimumLevel = minimumLevel
    }

    public func log(
        level: LogLevel,
        message: String,
        metadata: [String: String]
    ) {
        guard level >= minimumLevel else {
            return
        }

        let metadataString = metadata
            .sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value)" }
            .joined(separator: " ")

        logger.log(
            level: level.osLogType,
            """
            \(message, privacy: .public) \
            \(metadataString, privacy: .private)
            """
        )
    }
}

private extension LogLevel {

    var osLogType: OSLogType {
        switch self {
        case .trace, .debug:
            return .debug

        case .info:
            return .info

        case .notice, .warning:
            return .default

        case .error:
            return .error

        case .critical:
            return .fault
        }
    }
}

#endif
