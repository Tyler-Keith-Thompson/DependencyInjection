//
//  ParameterizedFactoryTestDefaultsTests.swift
//  DependencyInjection
//

import Atomics
import Testing
@testable import DependencyInjection

/// A parameter that isn't `Hashable`, so its factories use the `.unique`-only overloads.
private struct Session: Sendable {
    let id: String
}

/// Factories a library might declare, each parameterized like RESTService's transport.
private enum Library {
    // Hashable parameter
    static let sync = Factory { (config: String) in Configured("production", config) }
    static let syncThrowing = Factory { (config: String) throws -> Configured in throw TestError() }
    static let async = Factory { (config: String) async -> Configured in Configured("production", config) }
    static let asyncThrowing = Factory { (config: String) async throws -> Configured in throw TestError() }

    // Non-Hashable parameter, .unique only
    static let uniqueSync = Factory { (session: Session) in Configured("production", session.id) }
    static let uniqueSyncThrowing = Factory { (session: Session) throws -> Configured in throw TestError() }
    static let uniqueAsync = Factory { (session: Session) async -> Configured in Configured("production", session.id) }
    static let uniqueAsyncThrowing = Factory { (session: Session) async throws -> Configured in throw TestError() }

    static let cached = Factory(scope: .cached) { (config: String) in Configured("production", config) }
    static let asyncCached = Factory(scope: .cached) { (config: String) async -> Configured in Configured("production", config) }
}

/// The test doubles that library ships next to its factories.
private extension TestDefaults {
    static let library = TestDefaults {
        TestDefault {
            Library.sync.testValue { Configured("test", $0) }
            Library.syncThrowing.testValue { Configured("test", $0) }
            Library.async.testValue { Configured("test", $0) }
            Library.asyncThrowing.testValue { Configured("test", $0) }
        }
        TestDefault {
            Library.uniqueSync.testValue { Configured("test", $0.id) }
            Library.uniqueSyncThrowing.testValue { Configured("test", $0.id) }
            Library.uniqueAsync.testValue { Configured("test", $0.id) }
            Library.uniqueAsyncThrowing.testValue { Configured("test", $0.id) }
        }
        TestDefault {
            Library.cached.testValue { Configured("test", $0) }
            Library.asyncCached.testValue { Configured("test", $0) }
        }
    }

    /// What a consumer writes: the library's set, plus its own.
    static let consumer = TestDefaults {
        .library
        TestDefault { Library.sync.testValue { Configured("consumer", $0) } }
    }
}

struct ParameterizedFactoryTestDefaultsTests {
    nonisolated(unsafe) let failTestBehavior = UnregisteredBehavior.custom {
        Issue.record("Dependency for factory: \($0) not registered!")
    }

    @Test func eachHashableVariantResolvesThroughALibrarysTestDefaults() async throws {
        try await withTestContainer(defaults: .library, unregisteredBehavior: failTestBehavior) { () async throws -> Void in
            let sync = Library.sync("a")
            let syncThrowing = try Library.syncThrowing("b")
            let async = await Library.async("c")
            let asyncThrowing = try await Library.asyncThrowing("d")
            #expect((sync.name, sync.config) == ("test", "a"))
            #expect((syncThrowing.name, syncThrowing.config) == ("test", "b"))
            #expect((async.name, async.config) == ("test", "c"))
            #expect((asyncThrowing.name, asyncThrowing.config) == ("test", "d"))
        }
    }

    @Test func eachUniqueOnlyVariantResolvesThroughALibrarysTestDefaults() async throws {
        try await withTestContainer(defaults: .library, unregisteredBehavior: failTestBehavior) { () async throws -> Void in
            let sync = Library.uniqueSync(Session(id: "a"))
            let syncThrowing = try Library.uniqueSyncThrowing(Session(id: "b"))
            let async = await Library.uniqueAsync(Session(id: "c"))
            let asyncThrowing = try await Library.uniqueAsyncThrowing(Session(id: "d"))
            #expect((sync.name, sync.config) == ("test", "a"))
            #expect((syncThrowing.name, syncThrowing.config) == ("test", "b"))
            #expect((async.name, async.config) == ("test", "c"))
            #expect((asyncThrowing.name, asyncThrowing.config) == ("test", "d"))
        }
    }

    @Test func aConsumersDefaultsComposeWithTheLibrarysAndTheLaterOneWins() {
        withTestContainer(defaults: .consumer, unregisteredBehavior: failTestBehavior) {
            #expect(Library.sync("a").name == "consumer")
            #expect(Library.uniqueSync(Session(id: "a")).name == "test")
        }
    }

    @Test func aRegistrationInTheTestOverridesTheDefault() {
        withTestContainer(defaults: .library, unregisteredBehavior: failTestBehavior) {
            Library.sync.register { Configured("registered", $0) }
            Library.uniqueSync.register { Configured("registered", $0.id) }
            #expect(Library.sync("a").name == "registered")
            #expect(Library.uniqueSync(Session(id: "a")).name == "registered")
            Library.sync.popRegistration()
            #expect(Library.sync("a").name == "test")
        }
    }

    @Test func eachTestContainerGetsItsOwnCachedValuePerParameter() {
        let first = withTestContainer(defaults: .library, unregisteredBehavior: failTestBehavior) {
            let value = Library.cached("a")
            #expect(Library.cached("a") === value)
            #expect(Library.cached("b") !== value)
            return value
        }
        let second = withTestContainer(defaults: .library, unregisteredBehavior: failTestBehavior) { Library.cached("a") }
        #expect(first !== second)
        #expect(first.name == "test")
    }

    @Test func concurrentTestContainersNeverShareCachedValuesFromTheDefaults() async {
        // An unregistered resolve stops the test with fatalError, the default. The values are
        // returned, not their identifiers, so none is freed and its address reused before the check.
        let values = await withTaskGroup(of: [Configured].self) { group in
            for _ in 0..<50 {
                group.addTask {
                    await withTestContainer(defaults: .library) {
                        let sync = Library.cached("a")
                        #expect(Library.cached("a") === sync)
                        let async = await Library.asyncCached("a")
                        #expect(await Library.asyncCached("a") === async)
                        #expect(sync.name == "test" && async.name == "test")
                        return [sync, async]
                    }
                }
            }
            var all = [Configured]()
            for await pair in group { all += pair }
            return all
        }
        #expect(values.count == 100)
        #expect(Set(values.map(ObjectIdentifier.init)).count == 100)
    }

    @Test func withoutADefaultAnUnregisteredResolveStillTriggersTheUnregisteredBehavior() {
        let unregistered = ManagedAtomic(0)
        withTestContainer(unregisteredBehavior: .custom { _ in unregistered.wrappingIncrement(ordering: .relaxed) }) {
            _ = Library.sync("a")
            _ = Library.uniqueSync(Session(id: "a"))
        }
        #expect(unregistered.load(ordering: .relaxed) == 2)
    }
}
