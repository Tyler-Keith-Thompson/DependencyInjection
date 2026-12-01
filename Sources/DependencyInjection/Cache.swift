//
//  Cache.swift
//  DependencyInjection
//
//  Created by Tyler Thompson on 8/1/24.
//
import Foundation

/// A protocol representing a dependency cache that can be cleared.
///
/// Caches are used by ``CachedScope`` and ``SharedScope`` to store resolved instances.
/// A value lives on the container that registers the resolver it came from: the root container
/// for the factory's own resolver, or the nested container that registered an override. A test
/// container keeps its own values, so tests never see the app's values or each other's.
///
/// Two built-in implementations are provided:
/// - `StrongCache` -- retains the cached value indefinitely (used by ``CachedScope``)
/// - `WeakCache` -- holds a weak reference that allows deallocation (used by ``SharedScope``)
public protocol Cache: Sendable {
    /// Removes the cached values the current container can resolve: its own, and those of the
    /// containers above it up to the nearest test container or the root.
    func clear()
}

extension Cache {
    func hasValue(in container: Container) -> Bool {
        (self as? _Cache)?.hasValue(in: container) ?? false
    }

    func value(in container: Container) -> Any? {
        (self as? _Cache)?.value(in: container)
    }

    func register(_ dependency: Any, in container: Container) {
        (self as? _Cache)?.register(dependency, in: container)
    }

    func clear(in container: Container) {
        (self as? _Cache)?.clear(in: container)
    }
}

/// A cache that stores one entry per container and can drop the entry for a
/// deallocated container.
protocol ContainerScopedCache: AnyObject {
    func removeEntry(for id: ObjectIdentifier)
}

struct WeakContainerCache {
    weak var cache: (any ContainerScopedCache)?
}

protocol _Cache {
    func hasValue(in container: Container) -> Bool

    func value(in container: Container) -> Any?

    func register(_ dependency: Any, in container: Container)

    func clear(in container: Container)
}

extension Container {
    /// This container and the ones above it whose cached values it can resolve: up to the
    /// nearest test container, or the root.
    var cacheChain: [Container] {
        var chain = [Container]()
        var container: Container? = self
        while let current = container {
            chain.append(current)
            if current is TestContainer { break }
            container = current.parent
        }
        return chain
    }
}

@available(iOS 13.0, macOS 10.15, tvOS 14.0, watchOS 7.0, *)
final class StrongCache: Cache, _Cache, ContainerScopedCache, @unchecked Sendable {
    private final class Entry {
        var registeredValue: Any?
        var hasValue: Bool = false
    }

    private var lock = NSRecursiveLock()
    private var storage = [ObjectIdentifier: Entry]()

    private func entry(for container: Container) -> Entry {
        let id = ObjectIdentifier(container)
        if let e = storage[id] { return e }
        let e = Entry()
        storage[id] = e
        container.trackCacheEntry(in: self)
        return e
    }

    /// The number of containers this cache currently holds entries for.
    var entryCount: Int {
        defer { lock.unlock() }
        lock.lock()
        return storage.count
    }

    func removeEntry(for id: ObjectIdentifier) {
        lock.lock()
        let removed = storage.removeValue(forKey: id)
        lock.unlock()
        // Release the cached value outside the lock; its deinit may free other
        // containers, which call back into this cache.
        _ = removed
    }

    func hasValue(in container: Container) -> Bool {
        defer { lock.unlock() }
        lock.lock()
        return storage[ObjectIdentifier(container)]?.hasValue ?? false
    }

    func value(in container: Container) -> Any? {
        defer { lock.unlock() }
        lock.lock()
        return storage[ObjectIdentifier(container)]?.registeredValue
    }

    func register(_ dependency: Any, in container: Container) {
        defer { lock.unlock() }
        lock.lock()
        let e = entry(for: container)
        e.registeredValue = dependency
        e.hasValue = true
    }

    func clear(in container: Container) {
        lock.lock()
        let e = storage[ObjectIdentifier(container)]
        let released = e?.registeredValue
        e?.registeredValue = nil
        e?.hasValue = false
        lock.unlock()
        _ = released
    }

    public func clear() {
        for container in Container.current.cacheChain {
            clear(in: container)
        }
    }
}

@available(iOS 13.0, macOS 10.15, tvOS 14.0, watchOS 7.0, *)
final class WeakCache: Cache, _Cache, ContainerScopedCache, @unchecked Sendable {
    private final class Entry {
        weak var value: AnyObject?
    }

    private var lock = NSRecursiveLock()
    private var storage = [ObjectIdentifier: Entry]()

    private func entry(for container: Container) -> Entry {
        let id = ObjectIdentifier(container)
        if let e = storage[id] { return e }
        let e = Entry()
        storage[id] = e
        container.trackCacheEntry(in: self)
        return e
    }

    /// The number of containers this cache currently holds entries for.
    var entryCount: Int {
        defer { lock.unlock() }
        lock.lock()
        return storage.count
    }

    func removeEntry(for id: ObjectIdentifier) {
        lock.lock()
        let removed = storage.removeValue(forKey: id)
        lock.unlock()
        // Release the cached value outside the lock; its deinit may free other
        // containers, which call back into this cache.
        _ = removed
    }

    func hasValue(in container: Container) -> Bool {
        defer { lock.unlock() }
        lock.lock()
        return storage[ObjectIdentifier(container)]?.value != nil
    }

    func value(in container: Container) -> Any? {
        defer { lock.unlock() }
        lock.lock()
        return storage[ObjectIdentifier(container)]?.value
    }

    func register(_ dependency: Any, in container: Container) {
        defer { lock.unlock() }
        lock.lock()
        entry(for: container).value = dependency as AnyObject
    }

    func clear(in container: Container) {
        defer { lock.unlock() }
        lock.lock()
        storage[ObjectIdentifier(container)]?.value = nil
    }

    public func clear() {
        for container in Container.current.cacheChain {
            clear(in: container)
        }
    }
}
