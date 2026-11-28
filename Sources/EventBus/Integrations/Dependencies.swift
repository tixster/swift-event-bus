#if Dependencies

public import Dependencies

private enum EventBusKey: DependencyKey {
    static let liveValue: any EventBusProtocol = EventBus()
    static let testValue: any EventBusProtocol = EventBus()
    static let previewValue: any EventBusProtocol = EventBus()
}

public extension DependencyValues {

    var eventBus: any EventBusProtocol {
        get { self[EventBusKey.self] }
        set { self[EventBusKey.self] = newValue }
    }

    var eventPublisher: any EventPublisher {
        eventBus
    }

    var eventSubscriber: any EventSubscriber {
        eventBus
    }

}

#endif
