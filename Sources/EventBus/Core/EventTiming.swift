@available(macOS 13, iOS 16, tvOS 16, watchOS 9, *)
public extension EventSubscription {
    /// Emits the latest envelope after a quiet interval. A normal finish flushes the last envelope.
    /// Cancel the consuming task to stop the operator and cancel the source subscription.
    func debounce(
        for interval: Duration,
        bufferingPolicy: BufferingPolicy = EventBusConfiguration.default.defaultBufferingPolicy
    ) -> AsyncStream<Element> {
        debounce(for: interval, clock: ContinuousClock(), bufferingPolicy: bufferingPolicy)
    }

    /// Debounces using the supplied clock for the quiet interval.
    func debounce(
        for interval: Duration,
        clock: some Clock<Duration>,
        bufferingPolicy: BufferingPolicy = EventBusConfiguration.default.defaultBufferingPolicy
    ) -> AsyncStream<Element> {
        timedStream(.debounce, interval: interval, clock: clock, bufferingPolicy: bufferingPolicy)
    }

    /// Emits the first envelope immediately and spaces subsequent emissions by at least `interval`.
    /// With `latest: true`, the most recent suppressed envelope is emitted when the interval ends.
    /// A normal finish waits for any trailing emission. Cancellation discards it.
    func throttle(
        for interval: Duration,
        latest: Bool = true,
        bufferingPolicy: BufferingPolicy = EventBusConfiguration.default.defaultBufferingPolicy
    ) -> AsyncStream<Element> {
        throttle(for: interval, latest: latest, clock: ContinuousClock(), bufferingPolicy: bufferingPolicy)
    }

    /// Throttles using the supplied clock to space out emissions.
    func throttle(
        for interval: Duration,
        latest: Bool = true,
        clock: some Clock<Duration>,
        bufferingPolicy: BufferingPolicy = EventBusConfiguration.default.defaultBufferingPolicy
    ) -> AsyncStream<Element> {
        timedStream(.throttle(latest: latest), interval: interval, clock: clock, bufferingPolicy: bufferingPolicy)
    }

    private func timedStream<Time: Clock<Duration>>(
        _ mode: TimedEventDelivery<Element, Time>.Mode,
        interval: Duration,
        clock: Time,
        bufferingPolicy: BufferingPolicy
    ) -> AsyncStream<Element> {
        precondition(interval >= .zero, "Event timing interval must not be negative")
        let (stream, output) = AsyncStream<Element>.makeStream(bufferingPolicy: bufferingPolicy.resolveAsyncStream())
        let delivery = TimedEventDelivery(mode: mode, interval: interval, clock: clock, output: output)
        let producer = Task {
            defer { output.finish() }
            for await envelope in self {
                guard !Task.isCancelled else { break }
                await delivery.receive(envelope)
            }
            cancel()
            await delivery.finish()
        }
        output.onTermination = { termination in
            if case .cancelled = termination {
                producer.cancel()
                self.cancel()
            }
        }
        return stream
    }
}

@available(macOS 13, iOS 16, tvOS 16, watchOS 9, *)
private actor TimedEventDelivery<Element: Sendable, Time: Clock<Duration>> {
    enum Mode: Sendable {
        case debounce
        case throttle(latest: Bool)
    }

    let mode: Mode
    let interval: Duration
    let output: AsyncStream<Element>.Continuation
    let clock: Time
    private var pending: Element?
    private var deadline: Time.Instant?
    private var timer: Task<Void, Never>?

    init(mode: Mode, interval: Duration, clock: Time, output: AsyncStream<Element>.Continuation) {
        self.mode = mode
        self.interval = interval
        self.clock = clock
        self.output = output
    }

    func receive(_ element: Element) {
        if interval == .zero {
            output.yield(element)
            return
        }

        let now = clock.now
        if let deadline, now >= deadline { emitPending(at: now) }

        switch mode {
        case .debounce:
            pending = element
            deadline = now.advanced(by: interval)
        case .throttle(let latest):
            if let deadline, now < deadline {
                if latest { pending = element }
            } else {
                output.yield(element)
                deadline = now.advanced(by: interval)
            }
        }

        if timer == nil, pending != nil, let deadline { schedule(at: deadline) }
    }

    func finish() async {
        timer?.cancel()
        timer = nil
        guard pending != nil, !Task.isCancelled else { return }
        if case .throttle = mode, let deadline {
            do { try await clock.sleep(until: deadline, tolerance: nil) } catch { return }
        }
        if !Task.isCancelled { emitPending(at: clock.now) }
    }

    private func schedule(at deadline: Time.Instant) {
        timer = Task { [weak self, clock] in
            do {
                try await clock.sleep(until: deadline, tolerance: nil)
            } catch {
                return
            }
            await self?.timerFired()
        }
    }

    private func timerFired() {
        guard !Task.isCancelled else { return }
        timer = nil
        guard pending != nil, let deadline else { return }
        let now = clock.now
        if now < deadline {
            schedule(at: deadline)
        } else {
            emitPending(at: now)
        }
    }

    private func emitPending(at now: Time.Instant) {
        guard let pending else { return }
        self.pending = nil
        switch mode {
        case .debounce: deadline = nil
        case .throttle: deadline = now.advanced(by: interval)
        }
        output.yield(pending)
    }
}
