//
//  ConstructorInjectedInitReadTests.swift
//  DependencyInjection
//

import Testing
import DependencyInjection

extension Container {
    fileprivate static let seededConfigured = Factory { (config: String) in Configured("production", config) }
}

/// Reading a `@ConstructorInjected` value in `init` through its `_name` resolver, to seed
/// other stored properties, as `InjectionMacros.md` shows.
struct ConstructorInjectedInitReadTests {
    @Test func syncValueSeedsAStoredPropertyInInit() {
        struct Example {
            @ConstructorInjected(Container.exampleDependency) var dependency: ExampleDependency
            let seeded: ExampleDependency

            init() {
                seeded = _dependency.wrappedValue
            }
        }

        withTestContainer {
            let override = ExampleDependency()
            Container.exampleDependency.register { override }
            let example = Example()
            #expect(example.seeded === override)
            #expect(example.dependency === override)
        }
    }

    @Test func syncThrowingValueSeedsAStoredPropertyInInit() throws {
        struct Example {
            @ConstructorInjected(Container.exampleThrowingDependency) var dependency: Result<ExampleThrowingDependency, any Error>
            let seeded: ExampleThrowingDependency?

            init() {
                seeded = try? _dependency.wrappedValue.get()
            }
        }

        try withTestContainer {
            let override = try ExampleThrowingDependency()
            Container.exampleThrowingDependency.register { override }
            let example = Example()
            #expect(example.seeded === override)
        }
    }

    @Test func asyncValueSeedsAStoredPropertyInInit() async {
        struct Example {
            @ConstructorInjected(Container.exampleAsyncDependency) var dependency: Task<ExampleAsyncDependency, Never>
            let seeded: Task<ExampleAsyncDependency, Never>

            init() {
                seeded = _dependency.wrappedValue
            }
        }

        await withTestContainer {
            let override = await ExampleAsyncDependency()
            Container.exampleAsyncDependency.register { override }
            let example = Example()
            #expect(await example.seeded.value === override)
        }
    }

    @Test func asyncThrowingValueSeedsAStoredPropertyInInit() async throws {
        struct Example {
            @ConstructorInjected(Container.exampleAsyncThrowingDependency) var dependency: Task<ExampleAsyncThrowingDependency, any Error>
            let seeded: Task<ExampleAsyncThrowingDependency, any Error>

            init() {
                seeded = _dependency.wrappedValue
            }
        }

        try await withTestContainer {
            let override = try await ExampleAsyncThrowingDependency()
            Container.exampleAsyncThrowingDependency.register { override }
            let example = Example()
            #expect(try await example.seeded.value === override)
        }
    }

    @Test func parameterizedValueSeedsAStoredPropertyInInit() {
        struct Example {
            @ConstructorInjected(Container.seededConfigured, "seed") var configured: Configured
            let label: String

            init() {
                label = _configured.wrappedValue.name + ":" + _configured.wrappedValue.config
            }
        }

        withTestContainer {
            Container.seededConfigured.register { Configured("mock", $0) }
            let example = Example()
            #expect(example.label == "mock:seed")
        }
    }
}
