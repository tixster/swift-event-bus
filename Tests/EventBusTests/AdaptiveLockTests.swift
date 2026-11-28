//
//  TestError.swift
//  swift-event-bus
//
//  Created by Кирилл Тила on 28.11.2026.
//


import Testing
@testable import EventBus

@Test
func concurrentMutation() async {
    let storage = AdaptiveLock(0)

    await withTaskGroup(of: Void.self) { group in
        for _ in 0..<100 {
            group.addTask {
                for _ in 0..<1_000 {
                    storage.withLock {
                        $0 += 1
                    }
                }
            }
        }
    }

    let result = storage.withLock { $0 }

    #expect(result == 100_000)
}

@Test
func unlockAfterThrowing() {
    enum TestError: Error {
        case failed
    }

    let storage = AdaptiveLock(0)

    #expect(throws: TestError.self) {
        try storage.withLock { _ in
            throw TestError.failed
        }
    }

    storage.withLock {
        $0 += 1
    }

    #expect(storage.withLock { $0 } == 1)
}

@Test
func backendSelection() {
    let storage = AdaptiveLock(0)

    #if os(Linux)

    #expect(storage.backend == .mutex)

    #elseif canImport(os)

    if #available(
        iOS 18,
        macOS 15,
        tvOS 18,
        watchOS 11,
        visionOS 2,
        *
    ) {
        #expect(storage.backend == .mutex)

    } else if #available(
        iOS 16,
        macOS 13,
        tvOS 16,
        watchOS 9,
        visionOS 1,
        *
    ) {
        #expect(storage.backend == .unfairLock)

    } else {
        #expect(storage.backend == .nsLock)
    }

    #endif
}

#if canImport(Darwin)
    @Test func olderAppleBackendsCanMutateState() {
        let legacy = NSLockStorage(0)
        legacy.withLock { $0 += 1 }
        #expect(legacy.withLock { $0 } == 1)

        #if canImport(os)
            if #available(iOS 16, macOS 13, tvOS 16, watchOS 9, visionOS 1, *) {
                let unfair = UnfairLockStorage(0)
                unfair.withLock { $0 += 1 }
                #expect(unfair.withLock { $0 } == 1)
            }
        #endif
    }
#endif
