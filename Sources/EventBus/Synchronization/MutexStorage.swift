#if canImport(Synchronization)

    import Synchronization

    @available(iOS 18, macOS 15, tvOS 18, watchOS 11, visionOS 2, *)
    final class MutexStorage<State: Sendable>: StateLock {

        private let storage: Mutex<State>

        init(_ initialState: State) {
            self.storage = Mutex(initialState)
        }

        func withLock<Result>(
            _ operation: (inout State) throws -> Result
        ) rethrows -> Result {
            try storage.withLock { try operation(&$0) }
        }

    }

#endif
