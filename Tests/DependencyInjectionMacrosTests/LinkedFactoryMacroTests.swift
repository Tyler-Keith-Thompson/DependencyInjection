//
//  LinkedFactoryMacroTests.swift
//  DependencyInjection
//
//  What @LazyRegister and @AutoRegister write, and what they refuse.
//

import Testing
import MacroTesting

@testable import DependencyInjectionMacros

@Suite(.macros(
    ["LazyRegister": LazyRegisterMacro.self,
     "AutoRegister": AutoRegisterSyncMacro.self,
     "AutoRegisterAsyncThrowing": AutoRegisterAsyncThrowingMacro.self,
     "AutoRegisterParameterized": AutoRegisterParameterizedSyncMacro.self],
    record: .never
))
struct LinkedFactoryMacroTests {
    @Test func lazyRegisterDeclaresTheSymbolWithoutDefiningIt() {
        assertMacro {
            """
            extension Container {
                @LazyRegister(scope: .cached) public static var myThing: AsyncThrowingFactory<any MyProtocol>
            }
            """
        } expansion: {
            """
            extension Container {
                public static var myThing: AsyncThrowingFactory<any MyProtocol> {
                    get {
                        _myThing
                    }
                }

                public typealias __LinkedDependency_myThing = any MyProtocol

                enum __LinkedResolver_myThing {
                    @_silgen_name("DependencyInjection.AutoRegister(myThing)")
                    static func resolve() async throws -> any MyProtocol
                }

                private static let _myThing: AsyncThrowingFactory<any MyProtocol> = Factory(scope: .cached) {
                    try await __LinkedResolver_myThing.resolve()
                }
            }
            """
        }
    }

    @Test func autoRegisterDefinesTheSymbol() {
        assertMacro {
            """
            @AutoRegister(Container.myThing)
            func register() -> any MyProtocol { MyThing() }
            """
        } expansion: {
            """
            func register() -> any MyProtocol { MyThing() }

            public enum __macro_local_12autoRegisterfMu_ {
                @_silgen_name("DependencyInjection.AutoRegister(myThing)") @used
                public static func resolve() -> Container.__LinkedDependency_myThing {
                    register()
                }
            }
            """
        }
    }

    @Test func autoRegisterCallsWithTheFunctionsOwnEffects() {
        assertMacro {
            """
            @AutoRegisterAsyncThrowing(Container.myThing)
            private func make() async -> MyThing { MyThing() }
            """
        } expansion: {
            """
            private func make() async -> MyThing { MyThing() }

            public enum __macro_local_12autoRegisterfMu_ {
                @_silgen_name("DependencyInjection.AutoRegister(myThing)") @used
                public static func resolve() async throws -> Container.__LinkedDependency_myThing {
                    await make()
                }
            }
            """
        }
    }

    @Test func autoRegisterRefusesStaticMembers() {
        assertMacro {
            """
            enum Registrations {
                @AutoRegister(Container.myThing)
                static func make() -> any MyProtocol { MyThing() }
            }
            """
        } diagnostics: {
            """
            enum Registrations {
                @AutoRegister(Container.myThing)
                ╰─ 🛑 @AutoRegister goes on a free function at file scope, not a member of a type
                static func make() -> any MyProtocol { MyThing() }
            }
            """
        }
    }

    @Test func lazyRegisterRefusesLet() {
        assertMacro {
            """
            extension Container {
                @LazyRegister static let myThing: SyncFactory<any MyProtocol>
            }
            """
        } diagnostics: {
            """
            extension Container {
                @LazyRegister static let myThing: SyncFactory<any MyProtocol>
                                     ┬──
                                     ╰─ 🛑 @LazyRegister needs 'static var', not 'let': a macro can't give a 'let' its value
            }
            """
        }
    }

    @Test func lazyRegisterRefusesAnInferredType() {
        assertMacro {
            """
            extension Container {
                @LazyRegister static var myThing = Factory { 1 }
            }
            """
        } diagnostics: {
            """
            extension Container {
                @LazyRegister static var myThing = Factory { 1 }
                                         ┬──────────────────────
                                         ╰─ 🛑 @LazyRegister supplies the factory; remove the initial value or accessors
            }
            """
        }
    }

    @Test func autoRegisterRefusesEffectsTheFactoryCantTake() {
        assertMacro {
            """
            @AutoRegister(Container.myThing)
            func register() throws -> any MyProtocol { MyThing() }
            """
        } diagnostics: {
            """
            @AutoRegister(Container.myThing)
            func register() throws -> any MyProtocol { MyThing() }
                         ┬──────────────────────────
                         ╰─ 🛑 @AutoRegister's function throws, but SyncFactory's resolver can't; declare the factory as SyncThrowingFactory or AsyncThrowingFactory
            """
        }
    }

    @Test func autoRegisterRefusesParameters() {
        assertMacro {
            """
            @AutoRegister(Container.myThing)
            func register(name: String) -> any MyProtocol { MyThing() }
            """
        } diagnostics: {
            """
            @AutoRegister(Container.myThing)
            func register(name: String) -> any MyProtocol { MyThing() }
                         ┬─────────────
                         ╰─ 🛑 @AutoRegister's function takes no parameters; resolve what it needs inside it
            """
        }
    }

    @Test func lazyRegisterDeclaresAParameterizedResolver() {
        assertMacro {
            """
            extension Container {
                @LazyRegister public static var client: ParameterizedSyncFactory<URLSession, any RESTClient>
            }
            """
        } expansion: {
            """
            extension Container {
                public static var client: ParameterizedSyncFactory<URLSession, any RESTClient> {
                    get {
                        _client
                    }
                }

                public typealias __LinkedParameter_client = URLSession

                public typealias __LinkedDependency_client = any RESTClient

                enum __LinkedResolver_client {
                    @_silgen_name("DependencyInjection.AutoRegister(client)")
                    static func resolve(_ parameter: URLSession) -> any RESTClient
                }

                private static let _client: ParameterizedSyncFactory<URLSession, any RESTClient> = Factory(scope: .unique) { (parameter: URLSession) in
                    __LinkedResolver_client.resolve(parameter)
                }
            }
            """
        }
    }

    @Test func autoRegisterPassesTheParameterUnderTheFunctionsLabel() {
        assertMacro {
            """
            @AutoRegisterParameterized(Container.client)
            func makeClient(session: URLSession) -> any RESTClient { Client(session: session) }
            """
        } expansion: {
            """
            func makeClient(session: URLSession) -> any RESTClient { Client(session: session) }

            public enum __macro_local_12autoRegisterfMu_ {
                @_silgen_name("DependencyInjection.AutoRegister(client)") @used
                public static func resolve(_ parameter: Container.__LinkedParameter_client) -> Container.__LinkedDependency_client {
                    makeClient(session: parameter)
                }
            }
            """
        }
    }

    @Test func autoRegisterPassesAnUnlabeledParameter() {
        assertMacro {
            """
            @AutoRegisterParameterized(Container.client)
            func makeClient(_ session: URLSession) -> any RESTClient { Client(session: session) }
            """
        } expansion: {
            """
            func makeClient(_ session: URLSession) -> any RESTClient { Client(session: session) }

            public enum __macro_local_12autoRegisterfMu_ {
                @_silgen_name("DependencyInjection.AutoRegister(client)") @used
                public static func resolve(_ parameter: Container.__LinkedParameter_client) -> Container.__LinkedDependency_client {
                    makeClient(parameter)
                }
            }
            """
        }
    }

    @Test func autoRegisterForAParameterizedFactoryNeedsTheParameter() {
        assertMacro {
            """
            @AutoRegisterParameterized(Container.client)
            func makeClient() -> any RESTClient { Client() }
            """
        } diagnostics: {
            """
            @AutoRegisterParameterized(Container.client)
            func makeClient() -> any RESTClient { Client() }
                           ┬─
                           ╰─ 🛑 @AutoRegister's function for a parameterized factory takes one parameter, the factory's, as in 'func makeClient(session: URLSession)'
            """
        }
    }
}
