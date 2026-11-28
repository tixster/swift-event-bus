protocol StateLock<State>: Sendable {
    associatedtype State

    func withLock<Result: Sendable>(
        _ operation: (inout State) throws -> Result
    ) rethrows -> Result
}
