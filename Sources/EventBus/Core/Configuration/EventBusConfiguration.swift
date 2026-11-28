public struct EventBusConfiguration: Sendable {

    public let deduplication: DeduplicationPolicy

    public let defaultBufferingPolicy: BufferingPolicy

    public init(
        deduplication: DeduplicationPolicy = .disabled,
        defaultBufferingPolicy: BufferingPolicy = .bufferingNewest(64)
    ) {
        self.deduplication = deduplication
        self.defaultBufferingPolicy = defaultBufferingPolicy
    }

    public static let `default` = Self()
}
