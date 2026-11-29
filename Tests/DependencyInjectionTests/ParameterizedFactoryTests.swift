//
//  ParameterizedFactoryTests.swift
//  DependencyInjection
//

import Atomics
import Testing
@testable import DependencyInjection

final class Configured: Sendable {
    let name: String
    let config: String
    init(_ name: String, _ config: String) {
        self.name = name
        self.config = config
    }
}

struct TestError: Error { }

struct ParameterizedFactoryTests {
    nonisolated(unsafe) let failTestBehavior = UnregisteredBehavior.custom {
        Issue.record("Dependency for factory: \($0) not registered!")
    }

    // MARK: Resolution and scopes

    @Test func syncResolvesWithTheParameter() {
        let factory = Factory { (config: String) in Configured("production", config) }
        withNestedContainer {
            #expect(factory("a").config == "a")
            #expect(factory("a") !== factory("a"))
        }
    }

    @Test func syncThrowingResolvesAndThrows() throws {
        let factory = Factory { (config: String) throws -> Configured in
            if config == "bad" { throw TestError() }
            return Configured("production", config)
        }
        try withNestedContainer {
            let value = try factory("a")
            #expect(value.config == "a")
            #expect(throws: TestError.self) { try factory("bad") }
        }
    }

    @Test func asyncResolvesWithTheParameter() async {
        let factory = Factory { (config: String) async in Configured("production", config) }
        await withNestedContainer {
            #expect(await factory("a").config == "a")
        }
    }

    @Test func asyncThrowingResolvesAndThrows() async throws {
        let factory = Factory { (config: String) async throws -> Configured in
            if config == "bad" { throw TestError() }
            return Configured("production", config)
        }
        try await withNestedContainer {
            let value = try await factory("a")
            #expect(value.config == "a")
            await #expect(throws: TestError.self) { try await factory("bad") }
        }
    }

    @Test func cachedKeepsOneValuePerParameter() {
        let factory = Factory(scope: .cached) { (config: String) in Configured("production", config) }
        withNestedContainer {
            let a = factory("a")
            #expect(factory("a") === a)
            #expect(factory("b") !== a)
            #expect(factory("b").config == "b")
        }
    }

    @Test func sharedKeepsOneLiveValuePerParameter() {
        let factory = Factory(scope: .shared) { (config: String) in Configured("production", config) }
        withNestedContainer {
            let a = factory("a")
            #expect(factory("a") === a)
            #expect(factory("b") !== a)
        }
    }

    @Test func registeringClearsCachedValuesForEveryParameter() {
        let factory = Factory(scope: .cached) { (config: String) in Configured("production", config) }
        withNestedContainer {
            _ = factory("a")
            _ = factory("b")
            factory.register { Configured("registered", $0) }
            #expect(factory("a").name == "registered")
            #expect(factory("b").name == "registered")
        }
    }

    @Test func asyncCachedDedupsEqualParametersOnly() async {
        let counter = Counter()
        let factory = Factory(scope: .cached) { (config: String) async -> Configured in
            await counter.increment(config)
            try? await Task.sleep(for: .milliseconds(20))
            return Configured("production", config)
        }
        await withNestedContainer {
            async let a1 = factory("a")
            async let a2 = factory("a")
            async let b = factory("b")
            let (first, second, other) = await (a1, a2, b)
            #expect(first === second)
            #expect(other !== first)
        }
        #expect(await counter.count("a") == 1)
        #expect(await counter.count("b") == 1)
    }

    // MARK: Test containers

    @Test func registeredMockIsReturnedForEveryVariant() async throws {
        let sync = Factory { (config: String) in Configured("production", config) }
        let syncThrowing = Factory { (config: String) throws in Configured("production", config) }
        let async = Factory { (config: String) async in Configured("production", config) }
        let asyncThrowing = Factory { (config: String) async throws in Configured("production", config) }
        try await withTestContainer(unregisteredBehavior: failTestBehavior) {
            sync.register { Configured("mock", $0) }
            syncThrowing.register { Configured("mock", $0) }
            async.register { Configured("mock", $0) }
            asyncThrowing.register { Configured("mock", $0) }
            #expect(sync("a").name == "mock")
            #expect(sync("a").config == "a")
            let throwing = try syncThrowing("a")
            #expect(throwing.name == "mock")
            #expect(await async("a").name == "mock")
            let asyncThrown = try await asyncThrowing("a")
            #expect(asyncThrown.name == "mock")
        }
    }

    @Test func useProductionResolvesTheRealOneForEveryVariant() async throws {
        let sync = Factory { (config: String) in Configured("production", config) }
        let syncThrowing = Factory { (config: String) throws in Configured("production", config) }
        let async = Factory { (config: String) async in Configured("production", config) }
        let asyncThrowing = Factory { (config: String) async throws in Configured("production", config) }
        try await withTestContainer(unregisteredBehavior: failTestBehavior) {
            sync.register { Configured("mock", $0) }
            sync.useProduction()
            syncThrowing.useProduction()
            async.useProduction()
            asyncThrowing.useProduction()
            #expect(sync("a").name == "production")
            let throwing = try syncThrowing("a")
            #expect(throwing.name == "production")
            #expect(await async("a").name == "production")
            let asyncThrown = try await asyncThrowing("a")
            #expect(asyncThrown.name == "production")
        }
    }

    @Test func unregisteredInTestContainerTriggersUnregisteredBehavior() {
        let factory = Factory { (config: String) in Configured("production", config) }
        let unregistered = ManagedAtomic(0)
        withTestContainer(unregisteredBehavior: .custom { _ in unregistered.wrappingIncrement(ordering: .relaxed) }) {
            _ = factory("a")
        }
        #expect(unregistered.load(ordering: .relaxed) == 1)
    }

    @Test func useParentContainerResolvesTheEnclosingRegistration() {
        let factory = Factory { (config: String) in Configured("production", config) }
        withNestedContainer {
            factory.register { Configured("parent", $0) }
            withTestContainer(unregisteredBehavior: failTestBehavior) {
                factory.useParentContainer()
                #expect(factory("a").name == "parent")
            }
        }
    }

    @Test func testDefaultsRegisterTheMock() {
        let factory = Factory { (config: String) in Configured("production", config) }
        let defaults = TestDefaults { TestDefault { factory.testValue { Configured("default", $0) } } }
        withTestContainer(defaults: defaults, unregisteredBehavior: failTestBehavior) {
            #expect(factory("a").name == "default")
        }
    }

    @Test func cachedValueInTestContainerDoesNotLeakOut() {
        let factory = Factory(scope: .cached) { (config: String) in Configured("production", config) }
        withNestedContainer {
            let outside = factory("a")
            withTestContainer(unregisteredBehavior: failTestBehavior) {
                factory.useProduction()
                #expect(factory("a") !== outside)
            }
            #expect(factory("a") === outside)
        }
    }

    @Test func parallelTestContainersWithDifferentParametersDoNotLeak() async {
        let factory = Factory(scope: .cached) { (config: String) async -> Configured in
            Configured("production", config)
        }
        await withTaskGroup(of: Void.self) { group in
            for i in 0..<50 {
                group.addTask {
                    await withTestContainer(unregisteredBehavior: failTestBehavior) {
                        let mine = "config-\(i)"
                        factory.register { Configured("mock-\(i)", $0) }
                        for _ in 0..<5 {
                            let resolved = await factory(mine)
                            #expect(resolved.name == "mock-\(i)")
                            #expect(resolved.config == mine)
                            await Task.yield()
                        }
                        // A parameter another container cached is still resolved here, by this container's mock.
                        let other = await factory("config-\((i + 1) % 50)")
                        #expect(other.name == "mock-\(i)")
                    }
                }
            }
        }
    }
}

actor Counter {
    private var counts = [String: Int]()
    func increment(_ key: String) { counts[key, default: 0] += 1 }
    func count(_ key: String) -> Int { counts[key, default: 0] }
}
