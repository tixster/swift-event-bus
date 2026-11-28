#if canImport(os)

    import os

    @available(iOS 16, macOS 13, tvOS 16, watchOS 9, visionOS 1, *)
    final class UnfairLockStorage<State: Sendable>: StateLock {

        private let storage: OSAllocatedUnfairLock<State>

        init(_ initialState: State) {
            self.storage = OSAllocatedUnfairLock(initialState: initialState)
        }

        func withLock<Result>(
            _ operation: (inout State) throws -> Result
        ) rethrows -> Result {
            try storage.withLockUnchecked(operation)
        }

    }

#endif
