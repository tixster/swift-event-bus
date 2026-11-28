public struct DeliveryReport: Sendable, Equatable {
    public let subscribers: Int
    public let enqueued: Int
    public let dropped: Int
    public let terminated: Int
    public init(
        subscribers: Int,
        enqueued: Int,
        dropped: Int,
        terminated: Int
    ) {
        self.subscribers = subscribers
        self.enqueued = enqueued
        self.dropped = dropped
        self.terminated = terminated
    }
}
