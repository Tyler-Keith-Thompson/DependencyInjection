//
//  AutoRegisterMacroTests.swift
//  DependencyInjection
//
//  DI-16 spike: what @AutoRegister writes, and what it refuses.
//

import Testing
import MacroTesting

@testable import DependencyInjectionMacros

@Suite(.macros(["AutoRegister": AutoRegisterMacro.self], record: .never))
struct AutoRegisterMacroTests {
    @Test func freeFunctionWritesARecordAndAKey() {
        assertMacro {
            """
            @AutoRegister(Container.myThing)
            func register() -> any MyProtocol { MyThing() }
            """
        } expansion: {
            """
            func register() -> any MyProtocol { MyThing() }

            private enum __macro_local_12autoRegisterfMu_ {
                #_dependencyInjectionRecord(kind: 0x64696C72, storing: DependencyInjection.LinkedRegistration(Container.myThing, register))
            }

            @_silgen_name("$dependencyinjection_autoregister_436f6e7461696e65722e6d795468696e67") @used nonisolated func __macro_local_15autoRegisterKeyfMu_() {
            }
            """
        }
    }

    @Test func staticFunctionWritesAStaticKey() {
        assertMacro {
            """
            enum Registrations {
                @AutoRegister(Container.myThing)
                static func make() async throws -> any MyProtocol { MyThing() }
            }
            """
        } expansion: {
            """
            enum Registrations {
                static func make() async throws -> any MyProtocol { MyThing() }

                private enum __macro_local_12autoRegisterfMu_ {
                    #_dependencyInjectionRecord(kind: 0x64696C72, storing: DependencyInjection.LinkedRegistration(Container.myThing, make))
                }

                @_silgen_name("$dependencyinjection_autoregister_436f6e7461696e65722e6d795468696e67") @used nonisolated static func __macro_local_15autoRegisterKeyfMu_() {
                }
            }
            """
        }
    }

    @Test func refusesParameters() {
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
}
