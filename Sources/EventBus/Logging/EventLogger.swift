public enum LogLevel: Int, Sendable, Comparable {

    case trace
    case debug
    case info
    case notice
    case warning
    case error
    case critical

    public static func < (
        lhs: Self,
        rhs: Self
    ) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

}

public protocol EventLogger: Sendable {

    func log(
        level: LogLevel,
        message: String,
        metadata: [String: String]
    )

}

public extension EventLogger {

    func log(
        level: LogLevel,
        message: String
    ) {
        log(level: level, message: message, metadata: [:])
    }

}

public struct NoopLogger: EventLogger {
    public init() {}
    public func log(
        level: LogLevel,
        message: String,
        metadata: [String: String]
    ) {}
}

#if canImport(Darwin) && canImport(os)

public typealias DefaultLogger = DarwinLogger

#elseif SwiftLog

public typealias DefaultLogger = SwiftLogLogger

#else

public typealias DefaultLogger = NoopLogger

#endif
