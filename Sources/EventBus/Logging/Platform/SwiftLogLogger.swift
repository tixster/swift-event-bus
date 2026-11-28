#if SwiftLog && !canImport(Darwin)

    public import Logging

    public struct SwiftLogLogger: EventLogger {

        private let logger: Logging.Logger

        public init(
            logger: Logging.Logger = Logging.Logger(label: "swift-event-bus")
        ) {
            self.logger = logger
        }

        public func log(
            level: LogLevel,
            message: String,
            metadata: [String: String]
        ) {
            logger
                .log(
                    level: level.swiftLogLevel,
                    Logging.Logger.Message(stringLiteral: message),
                    metadata: metadata.mapValues { .string($0) }
                )
        }

    }

    private extension LogLevel {

        var swiftLogLevel: Logging.Logger.Level {
            switch self {
            case .trace: .trace
            case .debug: .debug
            case .info: .info
            case .notice: .notice
            case .warning: .warning
            case .error: .error
            case .critical: .critical
            }
        }

    }

#endif
