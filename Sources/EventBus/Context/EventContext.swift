#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

public enum EventContext {

    @TaskLocal
    public static var currentEventID: UUID?

    @TaskLocal
    public static var correlationID: UUID?

    @TaskLocal
    public static var values: EventContextValues = EventContextValues()

}

public protocol EventContextKey {
    associatedtype Value: Sendable
}

public struct EventContextValues: Sendable {
    private var storage: [
        ObjectIdentifier: any Sendable
    ] = [:]

    public init() {}

    public subscript<Key: EventContextKey>(_ key: Key.Type) -> Key.Value? {
        get { storage[ObjectIdentifier(key)] as? Key.Value }
        set { storage[ObjectIdentifier(key)] = newValue }
    }

}
