//
//  Container.swift
//  DependencyInjection
//
//  Created by Tyler Thompson on 7/31/24.
//
import Foundation
import Atomics

/// The dependency resolution context.
///
/// `Container` holds the registration stacks for all factories and resolves dependencies
/// by walking a parent-child hierarchy. There is always a global default container,
/// and the framework uses Swift's `ServiceContext` to propagate the ``current`` container
/// through async call chains.
///
/// You typically interact with `Container` in two ways:
///
/// 1. **Define factories** as static properties on `Container`:
///
///    ```swift
///    extension Container {
///        static let logger = Factory { ConsoleLogger() as Logger }
///    }
///    ```
///
/// 2. **Access the current container** for context propagation:
///
///    ```swift
///    let container = Container.current
///    Task.detached {
///        withContainer(container) {
///            // Container.current is restored here
///        }
///    }
///    ```
///
/// Containers form a hierarchy via ``withNestedContainer(operation:)``. Child containers
/// inherit registrations from their parent but can override them independently.
public class Container: @unchecked Sendable {
    private let lock = NSRecursiveLock()
    private var storage = [AnyHashable: StorageBase]()
    private var _fatalErrorOnResolve = ManagedAtomic(false)
    var fatalErrorOnResolve: Bool {
        get { _fatalErrorOnResolve.load(ordering: .sequentiallyConsistent) }
        set { _fatalErrorOnResolve.store(newValue, ordering: .sequentiallyConsistent) }
    }

    var parent: Container?

    private let cacheTrackingLock = NSLock()
    private var cachesWithEntries = [ObjectIdentifier: WeakContainerCache]()

    init(parent: Container? = nil) {
        self.parent = parent
    }

    deinit {
        // Caches key entries by this container's address. Remove them before the memory is
        // freed, or a new container allocated at the same address would read them.
        // Nothing else can reach this container now, so no cache can add a new entry for it.
        let id = ObjectIdentifier(self)
        for tracked in cachesWithEntries.values {
            tracked.cache?.removeEntry(for: id)
        }
    }

    /// Called by a cache when it creates an entry for this container, so the entry is
    /// removed when the container is deallocated.
    func trackCacheEntry(in cache: any ContainerScopedCache) {
        cacheTrackingLock.lock()
        defer { cacheTrackingLock.unlock() }
        cachesWithEntries[ObjectIdentifier(cache)] = WeakContainerCache(cache: cache)
    }

    /// The container a `.cached` or `.shared` value of `factory` lives on when resolved here: the
    /// nearest container, from this one up, that registers a resolver for it, stopping at a test
    /// container and at the root. With no registrations that is the root, so every container
    /// shares one value; an override's value stays in the container that registered it.
    func cacheHome<F: _Factory>(for factory: F) -> Container {
        var container = self
        while !(container is TestContainer),
              container.storage(for: factory)?.hasRegistrations != true,
              let parent = container.parent {
            container = parent
        }
        return container
    }

    func storage<F: _Factory>(for factory: F) -> Storage<F>? {
        lock.protect { (self.storage[factory] as? Storage<F>) }
    }

    func resolve<D>(factory: SyncFactory<D>, hasTaskLocalContext: Bool = false, file: String = #file, line: UInt = #line, function: String = #function) -> D {
        if fatalErrorOnResolve && !hasTaskLocalContext {
            fatalError(resolvedOutsideContainerMessage(dependency: D.self, file: file, line: line, function: function))
        }
        if let currentResolver = storage(for: factory)?.syncRegistrations.currentResolver() {
            return factory.scope.resolve(in: Container.current.cacheHome(for: factory), resolver: currentResolver)
        }
        // If no resolver found and parent is a TestContainer, delegate to parent's resolve method
        if let parent = parent {
            return parent.resolve(factory: factory, hasTaskLocalContext: true, file: file, line: line, function: function)
        }
        // Otherwise use the factory's default resolver
        return factory.scope.resolve(in: Container.current.cacheHome(for: factory), resolver: factory.resolver)
    }

    func resolve<D>(factory: SyncThrowingFactory<D>, hasTaskLocalContext: Bool = false, file: String = #file, line: UInt = #line, function: String = #function) throws -> D {
        if fatalErrorOnResolve && !hasTaskLocalContext {
            fatalError(resolvedOutsideContainerMessage(dependency: D.self, file: file, line: line, function: function))
        }
        if let currentResolver = storage(for: factory)?.syncThrowingRegistrations.currentResolver() {
            return try factory.scope.resolve(in: Container.current.cacheHome(for: factory), resolver: currentResolver)
        }
        // If no resolver found and parent is a TestContainer, delegate to parent's resolve method
        if let parent = parent {
            return try parent.resolve(factory: factory, hasTaskLocalContext: true, file: file, line: line, function: function)
        }
        // Otherwise use the factory's default resolver
        return try factory.scope.resolve(in: Container.current.cacheHome(for: factory), resolver: factory.resolver)
    }

    func resolve<D>(factory: AsyncFactory<D>, hasTaskLocalContext: Bool = false, file: String = #file, line: UInt = #line, function: String = #function) async -> D {
        if fatalErrorOnResolve && !hasTaskLocalContext {
            fatalError(resolvedOutsideContainerMessage(dependency: D.self, file: file, line: line, function: function))
        }
        if let currentResolver = storage(for: factory)?.asyncRegistrations.currentResolver() {
            return await factory.scope.resolve(in: Container.current.cacheHome(for: factory), resolver: currentResolver)
        }
        // If no resolver found and we have a parent, delegate to parent's resolve method
        if let parent = parent {
            return await parent.resolve(factory: factory, hasTaskLocalContext: true, file: file, line: line, function: function)
        }
        // Otherwise use the factory's default resolver
        return await factory.scope.resolve(in: Container.current.cacheHome(for: factory), resolver: factory.resolver)
    }

    func resolve<D>(factory: AsyncThrowingFactory<D>, hasTaskLocalContext: Bool = false, file: String = #file, line: UInt = #line, function: String = #function) async throws -> D {
        if fatalErrorOnResolve && !hasTaskLocalContext {
            fatalError(resolvedOutsideContainerMessage(dependency: D.self, file: file, line: line, function: function))
        }
        if let currentResolver = storage(for: factory)?.asyncThrowingRegistrations.currentResolver() {
            return try await factory.scope.resolve(in: Container.current.cacheHome(for: factory), resolver: currentResolver)
        }
        // If no resolver found and we have a parent, delegate to parent's resolve method
        if let parent = parent {
            return try await parent.resolve(factory: factory, hasTaskLocalContext: true, file: file, line: line, function: function)
        }
        // Otherwise use the factory's default resolver
        return try await factory.scope.resolve(in: Container.current.cacheHome(for: factory), resolver: factory.resolver)
    }

    func addResolver<D>(for factory: SyncFactory<D>, resolver: @escaping SyncFactory<D>.Resolver) {
        register(factory: factory).syncRegistrations.add(resolver: resolver)
    }

    func addResolver<D>(for factory: SyncThrowingFactory<D>, resolver: @escaping SyncThrowingFactory<D>.Resolver) {
        register(factory: factory).syncThrowingRegistrations.add(resolver: resolver)
    }

    func addResolver<D>(for factory: AsyncFactory<D>, resolver: @escaping AsyncFactory<D>.Resolver) {
        register(factory: factory).asyncRegistrations.add(resolver: resolver)
    }

    func addResolver<D>(for factory: AsyncThrowingFactory<D>, resolver: @escaping AsyncThrowingFactory<D>.Resolver) {
        register(factory: factory).asyncThrowingRegistrations.add(resolver: resolver)
    }

    func popResolver(for factory: some _Factory) {
        let storage = storage(for: factory)
        storage?.syncRegistrations.pop()
        storage?.syncThrowingRegistrations.pop()
        storage?.asyncRegistrations.pop()
        storage?.asyncThrowingRegistrations.pop()
    }

    @discardableResult func register<F: _Factory>(factory: F) -> Storage<F> {
        lock.protect {
            if let storage = storage[factory] as? Storage<F> {
                return storage
            } else {
                let newStorage = Storage(factory: factory)
                storage[factory] = newStorage
                return newStorage
            }
        }
    }

    func useProduction<F: _Factory>(on factory: F) {
        setTestResolution(.production, on: factory)
    }

    func useParentContainer<F: _Factory>(on factory: F) {
        setTestResolution(.parentContainer, on: factory)
    }

    /// Sets the mode on the nearest test container at or above this one, since only test
    /// containers read it. With no test container above, it does nothing.
    private func setTestResolution<F: _Factory>(_ resolution: TestResolution, on factory: F) {
        var container: Container? = self
        while let current = container {
            if let testContainer = current as? TestContainer {
                testContainer.register(factory: factory).testResolution = resolution
                return
            }
            container = current.parent
        }
    }
}

/// Where a test container gets a factory's value. The most recent of `useProduction()` and
/// `useParentContainer()` wins.
enum TestResolution: UInt8 {
    /// The test container's own registrations; unregistered behavior if there are none.
    case registrations
    /// The factory's production resolver.
    case production
    /// Whatever the container enclosing `withTestContainer` resolves.
    case parentContainer
}

extension Container {
    class StorageBase { }

    final class Storage<Factory: _Factory>: StorageBase, @unchecked Sendable {
        private let _testResolution = ManagedAtomic(TestResolution.registrations.rawValue)
        /// How a ``TestContainer`` resolves this factory. Only test containers read it.
        var testResolution: TestResolution {
            get { TestResolution(rawValue: _testResolution.load(ordering: .sequentiallyConsistent)) ?? .registrations }
            set { _testResolution.store(newValue.rawValue, ordering: .sequentiallyConsistent) }
        }
        let syncRegistrations = SyncRegistrations<Factory.Dependency>()
        let syncThrowingRegistrations = SyncThrowingRegistrations<Factory.Dependency>()
        let asyncRegistrations = AsyncRegistrations<Factory.Dependency>()
        let asyncThrowingRegistrations = AsyncThrowingRegistrations<Factory.Dependency>()

        /// Whether this container registers a resolver for the factory.
        var hasRegistrations: Bool {
            syncRegistrations.currentResolver() != nil
                || syncThrowingRegistrations.currentResolver() != nil
                || asyncRegistrations.currentResolver() != nil
                || asyncThrowingRegistrations.currentResolver() != nil
        }

        init(factory: Factory) { }
    }
}
