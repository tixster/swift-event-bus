public protocol Event: Sendable {
    static var eventName: String { get }
}

public extension Event {
    static var eventName: String {
        String(reflecting: Self.self)
    }

}
