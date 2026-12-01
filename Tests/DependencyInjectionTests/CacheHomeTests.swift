//
//  CacheHomeTests.swift
//  DependencyInjection
//

import Foundation
import Testing
import Atomics
@testable import DependencyInjection

final class HomeDep: Sendable {
    let label: String
    init(_ label: String = "") { self.label = label }
}

/// A `.cached` or `.shared` value lives on the container that registers its resolver: the root
/// for the factory's own resolver, the nested container for an override, and the test container
/// in tests.
///
/// `Container.default` stops on any resolution while a test container is open anywhere in the
/// process, and other suites run tests concurrently, so most of these tests stand a fresh
/// parentless container (`app`) in for it. `cacheHome` treats both the same.
struct CacheHomeTests {
    nonisolated(unsafe) let failTestBehavior = UnregisteredBehavior.custom {
        Issue.record("Dependency for factory: \($0) not registered!")
    }

    // MARK: One value per app, whichever container resolves first

    @Test func theDefaultContainerIsTheHomeOfAnUnregisteredFactory() {
        let factory = Factory(scope: .cached) { HomeDep() }
        withContainer(.default) {
            withNestedContainer {
                withNestedContainer {
                    #expect(Container.current.cacheHome(for: factory) === Container.default)
                }
            }
        }
    }

    @Test(arguments: [Scope.cached, Scope.shared])
    func syncNestedFirstThenRootShareOneValue(scope: Scope) {
        withContainer(Container()) {
            let factory = Factory(scope: scope) { HomeDep() }
            var captured: Container?
            let nested = withNestedContainer {
                captured = Container.current
                return withNestedContainer { factory() }
            }
            #expect(factory() === nested)
            #expect(withContainer(captured!) { factory() } === nested)
            withExtendedLifetime(nested) { }
        }
    }

    @Test(arguments: [Scope.cached, Scope.shared])
    func syncThrowingNestedFirstThenRootShareOneValue(scope: Scope) throws {
        try withContainer(Container()) {
            let factory = Factory(scope: scope) { () throws -> HomeDep in HomeDep() }
            let nested = try withNestedContainer { try factory() }
            #expect(try factory() === nested)
            withExtendedLifetime(nested) { }
        }
    }

    @Test(arguments: [Scope.cached, Scope.shared])
    func asyncNestedFirstThenRootShareOneValue(scope: Scope) async {
        await withContainer(Container()) {
            let factory = Factory(scope: scope) { @Sendable () async -> HomeDep in HomeDep() }
            let nested = await withNestedContainer { await factory() }
            #expect(await factory() === nested)
            withExtendedLifetime(nested) { }
        }
    }

    @Test(arguments: [Scope.cached, Scope.shared])
    func asyncThrowingNestedFirstThenRootShareOneValue(scope: Scope) async throws {
        try await withContainer(Container()) {
            let factory = Factory(scope: scope) { @Sendable () async throws -> HomeDep in HomeDep() }
            let nested = try await withNestedContainer { try await factory() }
            #expect(try await factory() === nested)
            withExtendedLifetime(nested) { }
        }
    }

    @Test func asyncResolutionsFromSeveralNestedContainersRunTheResolverOnce() async {
        let calls = ManagedAtomic(0)
        let factory = Factory(scope: .cached) { @Sendable () async -> HomeDep in
            calls.wrappingIncrement(ordering: .relaxed)
            try? await Task.sleep(nanoseconds: 10_000_000)
            return HomeDep()
        }
        let values = await withContainer(Container()) {
            await withTaskGroup(of: HomeDep.self) { group in
                for _ in 0..<20 {
                    group.addTask { await withNestedContainer { await factory() } }
                }
                return await group.reduce(into: [HomeDep]()) { $0.append($1) }
            }
        }
        #expect(calls.load(ordering: .relaxed) == 1)
        #expect(values.allSatisfy { $0 === values[0] })
    }

    // MARK: Overrides stay in the container that registered them

    @Test(arguments: [Scope.cached, Scope.shared])
    func aNestedOverrideWinsAfterTheRootCachedAValue(scope: Scope) {
        withContainer(Container()) {
            let factory = Factory(scope: scope) { HomeDep("production") }
            let root = factory()
            withNestedContainer {
                factory.register { HomeDep("override") }
                let overridden = factory()
                #expect(overridden.label == "override")
                #expect(withNestedContainer { factory() } === overridden)
                factory.popRegistration()
                #expect(factory() === root)
                withExtendedLifetime(overridden) { }
            }
            #expect(factory() === root)
            withExtendedLifetime(root) { }
        }
    }

    @Test func aNestedOverrideNeverReachesTheRoot() {
        withContainer(Container()) {
            let factory = Factory(scope: .cached) { HomeDep("production") }
            withNestedContainer {
                factory.register { HomeDep("override") }
                #expect(factory().label == "override")
            }
            #expect(factory().label == "production")
        }
    }

    @Test func clearRemovesTheValueTheCurrentContainerResolves() throws {
        try withContainer(Container()) {
            let factory = Factory(scope: .cached) { HomeDep() }
            let root = factory()
            let scope = try #require(factory.scope as? CachedScope)
            withNestedContainer { scope.cache.clear() }
            #expect(factory() !== root)
        }
    }

    // MARK: Parameterized

    @Test func parameterizedKeepsOneValuePerParameterAcrossContainers() {
        withContainer(Container()) {
            let factory = Factory(scope: .cached) { (identifier: String) in HomeDep(identifier) }
            let a = withNestedContainer { factory("a") }
            let b = withNestedContainer { withNestedContainer { factory("b") } }
            #expect(a !== b)
            #expect(b.label == "b")
            #expect(factory("a") === a)
            #expect(factory("b") === b)
        }
    }

    @Test func asyncParameterizedKeepsOneValuePerParameterAcrossContainers() async {
        await withContainer(Container()) {
            let factory = Factory(scope: .cached) { @Sendable (identifier: String) async in HomeDep(identifier) }
            let a = await withNestedContainer { await factory("a") }
            #expect(await factory("a") === a)
            #expect(await factory("b") !== a)
        }
    }

    @Test func parameterizedNestedOverrideStaysInItsContainer() {
        withContainer(Container()) {
            let factory = Factory(scope: .cached) { (identifier: String) in HomeDep(identifier) }
            let root = factory("a")
            withNestedContainer {
                factory.register { HomeDep("override \($0)") }
                #expect(factory("a").label == "override a")
            }
            #expect(factory("a") === root)
        }
    }

    // MARK: Test isolation

    @Test func aTestContainerNeverSeesTheAppValue() {
        withContainer(Container()) {
            let factory = Factory(scope: .cached) { HomeDep() }
            let app = factory()
            withTestContainer(unregisteredBehavior: failTestBehavior) {
                factory.useProduction()
                let inTest = withNestedContainer { factory() }
                #expect(inTest !== app)
                #expect(factory() === inTest)
            }
            #expect(factory() === app)
        }
    }

    @Test func useParentContainerInATestStillCachesInTheTestContainer() {
        withContainer(Container()) {
            let factory = Factory(scope: .cached) { HomeDep() }
            let app = factory()
            withTestContainer(unregisteredBehavior: failTestBehavior) {
                factory.useParentContainer()
                let inTest = factory()
                #expect(inTest !== app)
                #expect(withNestedContainer { factory() } === inTest)
            }
        }
    }

    @Test func concurrentTestContainersEachGetTheirOwnValue() async {
        let factory = Factory(scope: .cached) { @Sendable () async -> HomeDep in
            try? await Task.sleep(nanoseconds: 1_000_000)
            return HomeDep()
        }
        let app = Container()
        let appValue = await withContainer(app) { await factory() }
        let perTest = await withContainer(app) {
            await withTaskGroup(of: ObjectIdentifier.self) { group in
                for _ in 0..<50 {
                    group.addTask {
                        await withTestContainer {
                            factory.useProduction()
                            let first = await withNestedContainer { await factory() }
                            #expect(first !== appValue)
                            await Task.yield()
                            #expect(await factory() === first)
                            return ObjectIdentifier(first)
                        }
                    }
                }
                return await group.reduce(into: [ObjectIdentifier]()) { $0.append($1) }
            }
        }
        #expect(Set(perTest).count == perTest.count)
        #expect(await withContainer(app) { await factory() } === appValue)
    }

    @Test func concurrentTestContainersRegisteringDoublesNeverSeeEachOther() async {
        let factory = Factory(scope: .cached) { HomeDep("production") }
        await withTaskGroup(of: Void.self) { group in
            for index in 0..<50 {
                group.addTask {
                    withTestContainer {
                        factory.register { HomeDep("test \(index)") }
                        #expect(withNestedContainer { factory() }.label == "test \(index)")
                        #expect(factory().label == "test \(index)")
                    }
                }
            }
        }
    }
}
