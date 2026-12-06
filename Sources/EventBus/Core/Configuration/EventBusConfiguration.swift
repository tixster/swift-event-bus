public struct EventBusConfiguration: Sendable {

    public let deduplication: DeduplicationPolicy

    public let defaultBufferingPolicy: BufferingPolicy

    /// Default number of accepted envelopes retained for each event type. Zero disables replay.
    public let replayCapacityPerType: Int
    private var replayOverrides: [ObjectIdentifier: Int] = [:]

    public init(
        deduplication: DeduplicationPolicy = .disabled,
        defaultBufferingPolicy: BufferingPolicy = .bufferingNewest(64)
    ) {
        self.init(
            deduplication: deduplication,
            defaultBufferingPolicy: defaultBufferingPolicy,
            replayCapacityPerType: 0
        )
    }

    public init(
        deduplication: DeduplicationPolicy = .disabled,
        defaultBufferingPolicy: BufferingPolicy = .bufferingNewest(64),
        replayCapacityPerType: Int
    ) {
        precondition(replayCapacityPerType >= 0, "Replay capacity must not be negative")
        self.deduplication = deduplication
        self.defaultBufferingPolicy = defaultBufferingPolicy
        self.replayCapacityPerType = replayCapacityPerType
    }

    public static let `default` = Self()

    /// Returns a copy with a replay capacity for this type. A capacity of zero disables replay for the type.
    public func withReplayCapacity<E: Event>(_ capacity: Int, for event: E.Type) -> Self {
        precondition(capacity >= 0, "Replay capacity must not be negative")
        var configuration = self
        configuration.replayOverrides[ObjectIdentifier(event)] = capacity
        return configuration
    }

    /// Returns the effective replay capacity for this type.
    public func replayCapacity<E: Event>(for event: E.Type) -> Int {
        replayOverrides[ObjectIdentifier(event)] ?? replayCapacityPerType
    }
}
