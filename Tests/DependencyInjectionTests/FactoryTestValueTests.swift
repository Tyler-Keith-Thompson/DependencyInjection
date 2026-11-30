//
//  FactoryTestValueTests.swift
//  DependencyInjection
//

import Testing
@testable import DependencyInjection

private final class Service: Sendable {
    let name: String
    init(_ name: String) { self.name = name }
}

private struct ResolveError: Error { }

private enum Factories {
    static let sync = Factory(testValue: { Service("test") }) { Service("production") }
    static let syncThrowing = Factory(testValue: { () throws -> Service in Service("test") }) { () throws -> Service in throw ResolveError() }
    static let async = Factory(testValue: { Service("test") }) { () async -> Service in Service("production") }
    static let asyncThrowing = Factory(testValue: { () async throws -> Service in Service("test") }) { () async throws -> Service in throw ResolveError() }
    static let cached = Factory(scope: .cached, testValue: { Service("test") }) { Service("production") }
    static let asyncCached = Factory(scope: .cached, testValue: { Service("test") }) { () async -> Service in Service("production") }
    static let overridden = Factory(testValue: { Service("test") }) { Service("production") }
    static let withDefaults = Factory(testValue: { Service("test") }) { Service("production") }
    static let production = Factory(testValue: { Service("test") }) { Service("production") }
    static let outside = Factory(testValue: { Service("test") }) { Service("production") }
    static let nested = Factory(scope: .cached, testValue: { Service("test") }) { Service("production") }
}

struct FactoryTestValueTests {
    let failTestBehavior = UnregisteredBehavior.custom {
        Issue.record("Dependency for factory: \($0) not registered!")
    }

    @Test func eachFactoryVariantResolvesItsTestValueInATestContainer() async throws {
        try await withTestContainer(unregisteredBehavior: failTestBehavior) { () async throws -> Void in
            let syncThrowing = try Factories.syncThrowing()
            let asyncThrowing = try await Factories.asyncThrowing()
            #expect(Factories.sync().name == "test")
            #expect(syncThrowing.name == "test")
            #expect(await Factories.async().name == "test")
            #expect(asyncThrowing.name == "test")
        }
    }

    @Test func eachTestContainerGetsItsOwnCachedTestValue() async throws {
        let first = withTestContainer(unregisteredBehavior: failTestBehavior) {
            let value = Factories.cached()
            #expect(Factories.cached() === value)
            return value
        }
        let second = withTestContainer(unregisteredBehavior: failTestBehavior) { Factories.cached() }
        #expect(first !== second)
        #expect(first.name == "test")
    }

    @Test func concurrentTestContainersEachGetTheirOwnCachedTestValue() async throws {
        // An unregistered resolve stops the test with fatalError, the default.
        let identifiers = await withTaskGroup(of: [ObjectIdentifier].self) { group in
            for _ in 0..<50 {
                group.addTask {
                    await withTestContainer {
                        let sync = Factories.cached()
                        #expect(Factories.cached() === sync)
                        let async = await Factories.asyncCached()
                        #expect(await Factories.asyncCached() === async)
                        #expect(sync.name == "test" && async.name == "test")
                        return [ObjectIdentifier(sync), ObjectIdentifier(async)]
                    }
                }
            }
            var all = [ObjectIdentifier]()
            for await ids in group { all += ids }
            return all
        }
        #expect(identifiers.count == 100)
        #expect(Set(identifiers).count == 100)
    }

    @Test func aRegistrationOverridesTheTestValue() {
        withTestContainer(unregisteredBehavior: failTestBehavior) {
            Factories.overridden.register { Service("registered") }
            #expect(Factories.overridden().name == "registered")
            Factories.overridden.popRegistration()
            #expect(Factories.overridden().name == "test")
        }
    }

    @Test func aTestDefaultOverridesTheTestValue() {
        let defaults = TestDefaults {
            TestDefault { Factories.withDefaults.testValue { Service("default") } }
        }
        withTestContainer(defaults: defaults, unregisteredBehavior: failTestBehavior) {
            #expect(Factories.withDefaults().name == "default")
        }
    }

    @Test func useProductionResolvesProductionNotTheTestValue() {
        withTestContainer(unregisteredBehavior: failTestBehavior) {
            Factories.production.useProduction()
            #expect(Factories.production().name == "production")
        }
        withTestContainer(unregisteredBehavior: failTestBehavior) {
            #expect(Factories.production().name == "test")
        }
    }

    @Test func aNestedContainerInsideATestContainerResolvesTheTestValue() {
        withTestContainer(unregisteredBehavior: failTestBehavior) {
            let outer = Factories.nested()
            withNestedContainer {
                #expect(Factories.nested() === outer)
                #expect(Factories.nested().name == "test")
            }
        }
    }

    @Test func outsideATestContainerTheTestValueIsNeverUsed() {
        // Resolving outside any container crashes while another test's test container is open,
        // so this resolves in a container of its own with the guard off.
        let container = Container()
        withContainer(container) {
            #expect(Factories.outside().name == "production")
            withNestedContainer {
                #expect(Factories.outside().name == "production")
            }
        }
    }
}
