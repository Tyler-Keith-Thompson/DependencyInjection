//
//  ParameterizedInjectionMacroTests.swift
//  DependencyInjection
//

import Atomics
import Testing
import DependencyInjection

extension Container {
    fileprivate static let configured = Factory { (config: String) in Configured("production", config) }
    fileprivate static let configuredThrowing = Factory { (config: String) throws -> Configured in
        if config == "bad" { throw TestError() }
        return Configured("production", config)
    }
    fileprivate static let configuredAsync = Factory { (config: String) async in Configured("production", config) }
    fileprivate static let configuredAsyncThrowing = Factory { (config: String) async throws -> Configured in
        if config == "bad" { throw TestError() }
        return Configured("production", config)
    }
}

extension Container {
    fileprivate static let unhashable = Factory { (config: UnhashableConfig) in Configured("production", config.name) }
    fileprivate static let unhashableAsync = Factory { (config: UnhashableConfig) async in Configured("production", config.name) }
}

private enum Configs {
    static let weather = "weather"
    static let unhashable = UnhashableConfig("unhashable")
}

struct ParameterizedInjectionMacroTests {
    // MARK: @Injected

    @Test func injectedResolvesWithTheParameterOnEveryAccess() {
        final class Example {
            @Injected(Container.configured, Configs.weather) var sync: Configured
            @Injected(Container.configuredThrowing, "bad") var throwing: Result<Configured, any Error>
            @Injected(Container.configuredAsync, "async") var async: Task<Configured, Never>
            @Injected(Container.configuredAsyncThrowing, "asyncThrowing") var asyncThrowing: Task<Configured, any Error>
        }
        withTestContainer {
            let count = ManagedAtomic(0)
            Container.configured.register { config in
                count.wrappingIncrement(ordering: .sequentiallyConsistent)
                return Configured("mock", config)
            }
            Container.configuredThrowing.useProduction()
            let example = Example()
            #expect(example.sync.name == "mock")
            #expect(example.sync.config == "weather")
            #expect(count.load(ordering: .sequentiallyConsistent) == 2)
            #expect(throws: TestError.self) { try example.throwing.get() }
            #expect(example.$sync === Container.configured)
        }
    }

    @Test func injectedResolvesAsyncVariants() async throws {
        final class Example {
            @Injected(Container.configuredAsync, "async") var async: Task<Configured, Never>
            @Injected(Container.configuredAsyncThrowing, "asyncThrowing") var asyncThrowing: Task<Configured, any Error>
        }
        try await withTestContainer { () async throws in
            Container.configuredAsync.register { Configured("mock", $0) }
            Container.configuredAsyncThrowing.register { Configured("mock", $0) }
            let example = Example()
            #expect(await example.async.value.config == "async")
            #expect(try await example.asyncThrowing.value.config == "asyncThrowing")
        }
    }

    // MARK: @ConstructorInjected

    @Test func constructorInjectedResolvesOnceAtInit() async throws {
        final class Example {
            @ConstructorInjected(Container.configured, "sync") var sync: Configured
            @ConstructorInjected(Container.configuredThrowing, "throwing") var throwing: Result<Configured, any Error>
            @ConstructorInjected(Container.configuredAsync, "async") var async: Task<Configured, Never>
            @ConstructorInjected(Container.configuredAsyncThrowing, "bad") var asyncThrowing: Task<Configured, any Error>
        }
        try await withTestContainer { () async throws in
            let count = ManagedAtomic(0)
            Container.configured.register { config in
                count.wrappingIncrement(ordering: .sequentiallyConsistent)
                return Configured("mock", config)
            }
            Container.configuredThrowing.register { Configured("mock", $0) }
            Container.configuredAsync.register { Configured("mock", $0) }
            Container.configuredAsyncThrowing.useProduction()
            let example = Example()
            #expect(count.load(ordering: .sequentiallyConsistent) == 1)
            #expect(example.sync === example.sync)
            #expect(example.sync.config == "sync")
            #expect(count.load(ordering: .sequentiallyConsistent) == 1)
            #expect(try example.throwing.get().config == "throwing")
            #expect(await example.async.value.config == "async")
            await #expect(throws: TestError.self) { try await example.asyncThrowing.value }
            #expect(example.$asyncThrowing === Container.configuredAsyncThrowing)
        }
    }

    // MARK: @LazyInjected

    @Test func lazyInjectedResolvesOnFirstReadAndCaches() async throws {
        final class Example {
            @LazyInjected(Container.configured, "sync") var sync: Configured
            @LazyInjected(Container.configuredThrowing, "throwing") var throwing: Result<Configured, any Error>
            @LazyInjected(Container.configuredAsync, "async") var async: Task<Configured, Never>
            @LazyInjected(Container.configuredAsyncThrowing, "asyncThrowing") var asyncThrowing: Task<Configured, any Error>
        }
        try await withTestContainer { () async throws in
            let count = ManagedAtomic(0)
            Container.configured.register { config in
                count.wrappingIncrement(ordering: .sequentiallyConsistent)
                return Configured("mock", config)
            }
            Container.configuredThrowing.register { Configured("mock", $0) }
            Container.configuredAsync.register { Configured("mock", $0) }
            Container.configuredAsyncThrowing.register { Configured("mock", $0) }
            let example = Example()
            #expect(count.load(ordering: .sequentiallyConsistent) == 0)
            #expect(example.sync === example.sync)
            #expect(example.sync.config == "sync")
            #expect(count.load(ordering: .sequentiallyConsistent) == 1)
            #expect(try example.throwing.get().config == "throwing")
            #expect(await example.async.value.config == "async")
            #expect(try await example.asyncThrowing.value.config == "asyncThrowing")
        }
    }

    // MARK: Test container isolation

    /// Concurrent test containers each register their own resolver for the same parameterized
    /// factory; every macro in each sees only its own container's registration.
    @Test func concurrentTestContainersStayIsolated() async {
        final class Example {
            @Injected(Container.configured, "injected") var injected: Configured
            @ConstructorInjected(Container.configuredAsync, "constructor") var constructor: Task<Configured, Never>
            @LazyInjected(Container.configuredThrowing, "lazy") var lazy: Result<Configured, any Error>
        }
        await withTaskGroup(of: Void.self) { group in
            for iteration in 0..<50 {
                group.addTask {
                    await withTestContainer {
                        Container.configured.register { Configured("test \(iteration)", $0) }
                        Container.configuredAsync.register { Configured("test \(iteration)", $0) }
                        Container.configuredThrowing.register { Configured("test \(iteration)", $0) }
                        for _ in 0..<10 {
                            let example = Example()
                            #expect(example.injected.name == "test \(iteration)")
                            #expect(example.injected.config == "injected")
                            await Task.yield()
                            #expect(await example.constructor.value.name == "test \(iteration)")
                            #expect((try? example.lazy.get())?.name == "test \(iteration)")
                        }
                    }
                }
                group.addTask {
                    await withNestedContainer {
                        let example = Example()
                        #expect(example.injected.name == "production")
                        #expect(await example.constructor.value.name == "production")
                        #expect((try? example.lazy.get())?.config == "lazy")
                    }
                }
            }
        }
    }

    // MARK: Parameters that aren't Hashable

    @Test func everyInjectionMacroTakesANonHashableParameter() async {
        final class Example {
            @Injected(Container.unhashable, Configs.unhashable) var injected: Configured
            @ConstructorInjected(Container.unhashableAsync, Configs.unhashable) var constructor: Task<Configured, Never>
            @LazyInjected(Container.unhashable, Configs.unhashable) var lazy: Configured
        }
        await withTestContainer {
            Container.unhashable.register { Configured("mock", $0.name) }
            Container.unhashableAsync.register { Configured("mock async", $0.name) }
            let example = Example()
            #expect(example.injected.name == "mock")
            #expect(example.injected.config == "unhashable")
            #expect(await example.constructor.value.name == "mock async")
            #expect(example.lazy.config == "unhashable")
            #expect(example.$injected === Container.unhashable)
        }
    }
}
