#if canImport(SwiftUI)
    public import SwiftUI

    public extension View {
        /// Handles events on the main actor while this view's task is active.
        /// The subscription is cancelled when SwiftUI cancels the task or the bus changes.
        func onEvent<E: Event>(
            _ type: E.Type,
            from bus: EventBus,
            bufferingPolicy: BufferingPolicy? = nil,
            perform: @escaping @MainActor @Sendable (EventEnvelope<E>) async -> Void
        ) -> some View {
            let id = EventTaskID(
                bus: ObjectIdentifier(bus),
                event: ObjectIdentifier(type),
                bufferingPolicy: bufferingPolicy
            )
            return task(id: id) { @MainActor in
                await bus.consume(type, bufferingPolicy: bufferingPolicy) { envelope in
                    await perform(envelope)
                }
            }
        }
    }

    private struct EventTaskID: Equatable {
        let bus: ObjectIdentifier
        let event: ObjectIdentifier
        let bufferingPolicy: BufferingPolicy?
    }
#endif
