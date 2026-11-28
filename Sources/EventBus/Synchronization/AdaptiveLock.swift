enum LockBackend: String, Sendable {
    case nsLock
    case unfairLock
    case mutex
}

final class AdaptiveLock<State: Sendable>: Sendable {

    private let storage: any StateLock<State>
    let backend: LockBackend

    init(_ initialState: State) {

        #if canImport(Darwin)
            if #available(iOS 18, macOS 15, tvOS 18, watchOS 11, visionOS 2, *) {
                storage = MutexStorage(initialState)
                backend = .mutex
            } else if #available(iOS 16, macOS 13, tvOS 16, watchOS 9, visionOS 1, *) {
                storage = UnfairLockStorage(initialState)
                backend = .unfairLock
            } else {
                storage = NSLockStorage(initialState)
                backend = .nsLock
            }
        #elseif canImport(Synchronization)
            storage = MutexStorage(initialState)
            backend = .mutex
        #else
            #error("AdaptiveLock requires Synchronization on non-Apple platforms")
        #endif

    }

    func withLock<Result: Sendable>(
        _ operation: (inout State) throws -> Result
    ) rethrows -> Result {
        try storage.withLock(operation)
    }

}
