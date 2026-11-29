//
//  ParameterizedInjectionMacroTests.swift
//  DependencyInjection
//

import Testing
import MacroTesting

@testable import DependencyInjectionMacros

/// A second macro argument is a parameterized factory's parameter: the resolver is given it, and
/// `$name` is a stored `let` of the factory, since its type names a parameter type the
/// declaration doesn't spell.
struct ParameterizedInjectionMacroTests {
    @Test(.macros(["Injected": InjectedSyncMacro.self], record: .never))
    func injectedPassesTheParameterAndStoresTheFactory() {
        assertMacro {
            """
            public class Example {
                @Injected(Container.client, Configuration.weather) public var client: Client
            }
            """
        } expansion: {
            """
            public class Example {
                public var client: Client {
                    get {
                        _client.wrappedValue
                    }
                }

                private  let _client = InjectedResolver(Container.client, Configuration.weather, file: #file, line: #line, function: #function)

                public let $client = Container.client
            }
            """
        }
    }

    @Test(.macros(["ConstructorInjected": ConstructorInjectedAsyncThrowingMacro.self], record: .never))
    func constructorInjectedAsyncThrowing() {
        assertMacro {
            """
            class Example {
                @ConstructorInjected(Container.client, "weather") private var client: Task<Client, any Error>
            }
            """
        } expansion: {
            """
            class Example {
                private var client: Task<Client, any Error> {
                    get {
                        _client.wrappedValue
                    }
                }

                private  let _client = ConstructorInjectedResolver(Container.client, "weather", file: #file, line: #line, function: #function)

                private let $client = Container.client
            }
            """
        }
    }

    @Test(.macros(["LazyInjected": LazyInjectedSyncThrowingMacro.self], record: .never))
    func lazyInjectedSyncThrowing() {
        assertMacro {
            """
            class Example {
                @LazyInjected(Container.client, 42) var client: Result<Client, any Error>
            }
            """
        } expansion: {
            """
            class Example {
                var client: Result<Client, any Error> {
                    get {
                        _client.wrappedValue
                    }
                }

                private  let _client = LazyInjectedResolver(Container.client, 42, file: #file, line: #line, function: #function)

                let $client = Container.client
            }
            """
        }
    }

    /// The unavailable one-argument overloads for parameterized factories expand with this macro.
    /// The compiler reports the overload's message; the expansion adds no error of its own.
    @Test(.macros(["Injected": MissingParameterMacro.self], record: .never))
    func aMissingParameterExpandsToAComputedPropertyOnly() {
        assertMacro {
            """
            class Example {
                @Injected(Container.client) var client: Client
            }
            """
        } expansion: {
            """
            class Example {
                var client: Client {
                    get {
                        fatalError("unreachable: the factory's parameter is missing")
                    }
                }
            }
            """
        }
    }
}
