//
//  ObservableInjectionTests.swift
//  DependencyInjection
//

#if canImport(Observation)
import Testing
import DependencyInjection
import Observation

// The injection macro goes first, then @ObservationIgnored. The other orders don't compile.
@available(macOS 14.0, iOS 17.0, watchOS 10.0, tvOS 17.0, *)
@Observable
final class ObservableWithInjectedDependencies {
    @Injected(Container.exampleDependency) @ObservationIgnored var injected: ExampleDependency
    @LazyInjected(Container.exampleDependency) @ObservationIgnored var lazyInjected: ExampleDependency
    @ConstructorInjected(Container.exampleDependency) @ObservationIgnored var constructorInjected: ExampleDependency
    var count = 0
}

struct ObservableInjectionTests {
    @available(macOS 14.0, iOS 17.0, watchOS 10.0, tvOS 17.0, *)
    @Test func injectionMacros_InObservableClass_ResolveAndLeaveTrackedPropertiesObservable() async throws {
        withTestContainer {
            let expected = ExampleDependency()
            Container.exampleDependency.register { expected }
            let model = ObservableWithInjectedDependencies()
            #expect(model.injected === expected)
            #expect(model.lazyInjected === expected)
            #expect(model.constructorInjected === expected)

            nonisolated(unsafe) var changed = false
            withObservationTracking {
                _ = model.count
            } onChange: {
                changed = true
            }
            model.count += 1
            #expect(changed)
        }
    }
}
#endif
