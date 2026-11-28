#if Metrics
import Metrics

public struct MetricsEventBusObserver: EventBusObserver {

    public init() {}

    public func record(_ observation: EventBusObservation) {
        let metric: String
        let event: String
        switch observation {
        case let .subscribed(_, name): (metric, event) = ("subscribed", name)
        case let .unsubscribed(_, name): (metric, event) = ("unsubscribed", name)
        case let .published(_, _, name, _): (metric, event) = ("published", name)
        case let .duplicate(_, name): (metric, event) = ("duplicates", name)
        case let .dropped(_, _, name): (metric, event) = ("dropped", name)
        case let .rejected(_, name): (metric, event) = ("rejected", name)
        case .shutdown:
            Counter(label: "eventbus.shutdown").increment()
            return
        }
        Counter(label: "eventbus.\(metric)", dimensions: [("event_name", event)]).increment()
    }

}

#endif
