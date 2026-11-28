public protocol EventBusObserver: Sendable {
    func record(_ observation: EventBusObservation)
}

public struct NoopEventBusObserver: EventBusObserver {
    public init() {}
    public func record(_ observation: EventBusObservation) {}
}

public struct CompositeEventBusObserver: EventBusObserver {
    private let observers: [any EventBusObserver]

    public init(observers: [any EventBusObserver]) {
        self.observers = observers
    }
    
    public func record(_ observation: EventBusObservation) {
        observers.forEach { $0.record(observation) }
    }
}
