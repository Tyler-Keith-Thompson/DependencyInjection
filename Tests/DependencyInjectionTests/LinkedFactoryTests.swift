//
//  LinkedFactoryTests.swift
//  DependencyInjection
//
//  ModuleA (LinkedFactoryExampleA) declares the factories with @LazyRegister; ModuleB
//  (LinkedFactoryExampleB) supplies them with @AutoRegister. This file never imports ModuleB:
//  its registrations reach the program because the test target links it.
//

import Testing
import DependencyInjection
import LinkedFactoryExampleA

final class LinkedMock: MyProtocol {
    let name: String
    init(_ name: String) { self.name = name }
}

// Resolving in Container.default directly trips leak detection while another test's
// withTestContainer runs, so production resolutions here go through a nested container.
struct LinkedFactoryTests {
    @Test func everyVariantResolvesModuleBsRegistration() async throws {
        try await withNestedContainer {
            let throwing = try Container.myThrowingThing()
            let asyncThrowing = try await Container.myAsyncThrowingThing()
            #expect(Container.myThing().name == "ModuleB sync")
            #expect(throwing.name == "ModuleB throwing")
            #expect(await Container.myAsyncThing().name == "ModuleB async")
            #expect(asyncThrowing.name == "ModuleB async throwing")
        }
    }

    @Test func parameterizedRegistrationsReceiveTheParameter() async throws {
        try await withNestedContainer {
            let throwing = try Container.myNamedThrowingThing("b")
            let asyncThrowing = try await Container.myNamedAsyncThrowingThing("d")
            #expect(Container.myNamedThing("a").name == "ModuleB sync a")
            #expect(throwing.name == "ModuleB throwing b")
            #expect(await Container.myNamedAsyncThing("c").name == "ModuleB async c")
            #expect(asyncThrowing.name == "ModuleB async throwing d")
        }
    }

    @Test func aLinkedFactoryTakesANonHashableParameter() {
        withNestedContainer {
            #expect(Container.myWrappedThing.scope is UniqueScope)
            #expect(Container.myWrappedThing(Wrapper(LinkedMock("a"))).name == "ModuleB wrapped a")
        }
    }

    @Test func parameterizedLinkedFactoriesKeepTheirScopePerParameter() throws {
        try withNestedContainer {
            // myNamedThrowingThing is .cached: one value per parameter.
            let x = try Container.myNamedThrowingThing("x")
            #expect(try Container.myNamedThrowingThing("x") === x)
            #expect(try Container.myNamedThrowingThing("y") !== x)
        }
    }

    @Test func aRegistrationStillOverridesAParameterizedLinkedResolver() {
        withNestedContainer {
            withNestedContainer {
                Container.myNamedThing.register { name in LinkedMock("nested \(name)") }
                #expect(Container.myNamedThing("a").name == "nested a")
            }
            #expect(Container.myNamedThing("a").name == "ModuleB sync a")
        }
    }

    @Test func linkedFactoriesKeepTheirScope() throws {
        try withNestedContainer {
            // myThrowingThing is .cached, myThing is .unique.
            let first = try Container.myThrowingThing()
            let second = try Container.myThrowingThing()
            #expect(first === second)
            #expect(Container.myThing() !== Container.myThing())
        }
    }

    @Test func theDeclarationIsOneFactory() {
        #expect(Container.myThing === Container.myThing)
    }

    @Test func aRegistrationStillOverridesTheLinkedResolver() {
        withNestedContainer {
            withNestedContainer {
                Container.myThing.register { LinkedMock("nested") }
                #expect(Container.myThing().name == "nested")
            }
            #expect(Container.myThing().name == "ModuleB sync")
        }
    }

    /// Two test containers and a nested container resolve the same linked factories at once.
    /// Each test container sees only its own registration, or production when it asks for it;
    /// the nested container sees ModuleB's registration throughout.
    @Test func concurrentTestContainersStayIsolated() async {
        await withTaskGroup(of: Void.self) { group in
            for iteration in 0..<50 {
                group.addTask {
                    await withTestContainer {
                        Container.myThing.register { LinkedMock("A\(iteration)") }
                        Container.myAsyncThrowingThing.register { LinkedMock("A async \(iteration)") }
                        for _ in 0..<20 {
                            #expect(Container.myThing().name == "A\(iteration)")
                            #expect((try? await Container.myAsyncThrowingThing())?.name == "A async \(iteration)")
                            await Task.yield()
                        }
                    }
                }
                group.addTask {
                    await withTestContainer {
                        Container.myThing.useProduction()
                        Container.myAsyncThrowingThing.register { LinkedMock("B async \(iteration)") }
                        for _ in 0..<20 {
                            #expect(Container.myThing().name == "ModuleB sync")
                            #expect((try? await Container.myAsyncThrowingThing())?.name == "B async \(iteration)")
                            await Task.yield()
                        }
                    }
                }
                group.addTask {
                    await withNestedContainer {
                        #expect(Container.myThing().name == "ModuleB sync")
                        #expect(await Container.myAsyncThing().name == "ModuleB async")
                    }
                }
            }
        }
    }

    #if compiler(>=6.2)
    @Test func anUnregisteredTestContainerResolutionStillStops() async {
        // A linked factory is like any other in a test container: unregistered means stop, not
        // a silent fall back to ModuleB's production resolver (D3).
        await #expect(processExitsWith: .failure) {
            withTestContainer {
                _ = Container.myThing()
            }
        }
    }
    #endif
}
