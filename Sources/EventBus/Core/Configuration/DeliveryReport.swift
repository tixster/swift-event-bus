public struct DeliveryReport: Sendable, Equatable {
    public struct Overflow: Sendable, Equatable {
        /// Subscribers whose full buffer rejected the published envelope.
        public let droppedIncoming: Int
        /// Subscribers whose buffer accepted the published envelope by evicting an older one.
        public let evictedBuffered: Int

        public init(droppedIncoming: Int, evictedBuffered: Int) {
            self.droppedIncoming = droppedIncoming
            self.evictedBuffered = evictedBuffered
        }
    }

    public let subscribers: Int
    public let enqueued: Int
    public let dropped: Int
    public let terminated: Int
    /// The breakdown of `dropped`, supplied by `EventBus` for every accepted publication.
    /// A report created with only a nonzero aggregate drop count has no breakdown.
    public let overflow: Overflow?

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
        self.overflow = dropped == 0 ? Overflow(droppedIncoming: 0, evictedBuffered: 0) : nil
    }

    public init(subscribers: Int, enqueued: Int, overflow: Overflow, terminated: Int) {
        self.subscribers = subscribers
        self.enqueued = enqueued
        self.dropped = overflow.droppedIncoming + overflow.evictedBuffered
        self.terminated = terminated
        self.overflow = overflow
    }

    /// Compares the aggregate delivery counts. Compare `overflow` to check the breakdown.
    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.subscribers == rhs.subscribers && lhs.enqueued == rhs.enqueued
            && lhs.dropped == rhs.dropped && lhs.terminated == rhs.terminated
    }
}
