#if canImport(Darwin)

    import Foundation

    final class NSLockStorage<State: Sendable>: @unchecked Sendable, StateLock {

        private let lock: NSLock = NSLock()
        private var state: State

        init(_ initialState: State) {
            self.state = initialState
        }

        func withLock<Result>(
            _ operation: (inout State) throws -> Result
        ) rethrows -> Result {
            lock.lock()
            defer { lock.unlock() }

            return try operation(&state)
        }

    }

#endif
