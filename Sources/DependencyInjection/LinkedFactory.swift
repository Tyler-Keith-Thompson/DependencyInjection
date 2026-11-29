//
//  LinkedFactory.swift
//  DependencyInjection
//
//  DI-16 spike: a factory declared in one module whose production resolver another module
//  supplies with `@AutoRegister`, found at run time through a LinkerSets record.
//

import Foundation
@_exported import LinkerSetsRuntime

// MARK: - Declaring a linked factory

/// Creates a synchronous factory whose production resolver another module supplies with
/// ``AutoRegister(_:)-(SyncFactory<T>)``.
///
/// Use it where a dependency is declared behind a protocol but the declaring module can't build
/// the implementation:
///
/// ```swift
/// // ModuleA
/// extension Container {
///     public static let myThing: SyncFactory<any MyProtocol> = LinkedFactory()
/// }
///
/// // ModuleB
/// import ModuleA
/// @AutoRegister(Container.myThing)
/// func makeMyThing() -> any MyProtocol { MyThing() }
/// ```
///
/// The first resolution of any factory applies every `@AutoRegister` linked into the program.
/// Resolving a linked factory that no linked module registers stops with a message naming it.
public func LinkedFactory<Dependency>(scope: Scope = .unique, file: String = #fileID, line: UInt = #line) -> SyncFactory<Dependency> {
    let slot = LinkedResolverSlot<() -> Dependency>(declaredAt: file, line: line)
    let factory = SyncFactory<Dependency>(scope: scope) { slot.resolver(dependency: Dependency.self)() }
    LinkedRegistrations.track(slot, for: factory)
    return factory
}

/// Creates a synchronous, throwing factory whose production resolver another module supplies
/// with `@AutoRegister`.
public func LinkedFactory<Dependency>(scope: Scope = .unique, file: String = #fileID, line: UInt = #line) -> SyncThrowingFactory<Dependency> {
    let slot = LinkedResolverSlot<() throws -> Dependency>(declaredAt: file, line: line)
    let factory = SyncThrowingFactory<Dependency>(scope: scope) { try slot.resolver(dependency: Dependency.self)() }
    LinkedRegistrations.track(slot, for: factory)
    return factory
}

/// Creates an asynchronous factory whose production resolver another module supplies with
/// `@AutoRegister`.
public func LinkedFactory<Dependency>(scope: Scope = .unique, file: String = #fileID, line: UInt = #line) -> AsyncFactory<Dependency> {
    let slot = LinkedResolverSlot<@Sendable () async -> Dependency>(declaredAt: file, line: line)
    let factory = AsyncFactory<Dependency>(scope: scope) { await slot.resolver(dependency: Dependency.self)() }
    LinkedRegistrations.track(slot, for: factory)
    return factory
}

/// Creates an asynchronous, throwing factory whose production resolver another module supplies
/// with `@AutoRegister`.
public func LinkedFactory<Dependency>(scope: Scope = .unique, file: String = #fileID, line: UInt = #line) -> AsyncThrowingFactory<Dependency> {
    let slot = LinkedResolverSlot<@Sendable () async throws -> Dependency>(declaredAt: file, line: line)
    let factory = AsyncThrowingFactory<Dependency>(scope: scope) { try await slot.resolver(dependency: Dependency.self)() }
    LinkedRegistrations.track(slot, for: factory)
    return factory
}

// MARK: - The record @AutoRegister writes

/// One `@AutoRegister`: the factory it supplies and the function that builds its dependency.
///
/// `@AutoRegister` writes one of these into a LinkerSets record. Its initializers are public only
/// so the macro's expansion can call them from the module that registers.
public struct LinkedRegistration: Sendable {
    let factory: ObjectIdentifier
    let file: String
    let line: UInt
    let apply: @Sendable () -> Void

    public init<D>(_ factory: SyncFactory<D>, _ resolver: @escaping @Sendable () -> D, file: String = #fileID, line: UInt = #line) {
        self.init(factory, file: file, line: line) { (slot: LinkedResolverSlot<() -> D>) in slot.supply(resolver, file: file, line: line) }
    }

    public init<D>(_ factory: SyncThrowingFactory<D>, _ resolver: @escaping @Sendable () throws -> D, file: String = #fileID, line: UInt = #line) {
        self.init(factory, file: file, line: line) { (slot: LinkedResolverSlot<() throws -> D>) in slot.supply(resolver, file: file, line: line) }
    }

    public init<D>(_ factory: AsyncFactory<D>, _ resolver: @escaping @Sendable () async -> D, file: String = #fileID, line: UInt = #line) {
        self.init(factory, file: file, line: line) { (slot: LinkedResolverSlot<@Sendable () async -> D>) in slot.supply(resolver, file: file, line: line) }
    }

    public init<D>(_ factory: AsyncThrowingFactory<D>, _ resolver: @escaping @Sendable () async throws -> D, file: String = #fileID, line: UInt = #line) {
        self.init(factory, file: file, line: line) { (slot: LinkedResolverSlot<@Sendable () async throws -> D>) in slot.supply(resolver, file: file, line: line) }
    }

    private init<F: _Factory, Resolver>(_ factory: F, file: String, line: UInt, supply: @escaping @Sendable (LinkedResolverSlot<Resolver>) -> Void) {
        let id = ObjectIdentifier(factory)
        self.factory = id
        self.file = file
        self.line = line
        self.apply = {
            guard let slot = LinkedRegistrations.slot(for: id) as? LinkedResolverSlot<Resolver> else {
                fatalError("@AutoRegister at \(file):\(line) names a factory not declared with LinkedFactory(). Only a LinkedFactory() can be registered from another module.")
            }
            supply(slot)
        }
    }
}

// MARK: - Applying registrations

/// The registrations linked into the program, applied once, the first time any factory resolves.
enum LinkedRegistrations {
    /// `"dilr"`: DependencyInjection linked registration.
    static let kind = LinkerSetKind(rawValue: 0x6469_6C72)

    private static let lock = NSLock()
    nonisolated(unsafe) private static var slots = [ObjectIdentifier: AnyObject]()

    static func track(_ slot: AnyObject, for factory: some _Factory) {
        lock.lock(); defer { lock.unlock() }
        slots[ObjectIdentifier(factory)] = slot
    }

    static func slot(for factory: ObjectIdentifier) -> AnyObject? {
        lock.lock(); defer { lock.unlock() }
        return slots[factory]
    }

    /// Reads every record once and supplies each linked factory's resolver. Swift runs a static
    /// `let`'s initializer exactly once, even when the first resolutions race.
    private static let applied: Void = {
        let registrations = LinkerSet<LinkedRegistration>(kind: kind).values
        // Two registrations of one factory in separate images (dylibs, dlopen) get past the
        // linker's duplicate check, so check again here, before anything is supplied.
        var seen = [ObjectIdentifier: LinkedRegistration]()
        for registration in registrations {
            if let earlier = seen[registration.factory] {
                fatalError("Two @AutoRegister for one factory: \(earlier.file):\(earlier.line) and \(registration.file):\(registration.line). Link exactly one.")
            }
            seen[registration.factory] = registration
        }
        for registration in registrations {
            registration.apply()
        }
    }()

    static func applyOnce() {
        _ = applied
    }
}

/// Holds a linked factory's production resolver once a registration supplies it.
final class LinkedResolverSlot<Resolver>: @unchecked Sendable {
    private let lock = NSLock()
    private var resolver: Resolver?
    let file: String
    let line: UInt

    init(declaredAt file: String, line: UInt) {
        self.file = file
        self.line = line
    }

    func supply(_ resolver: Resolver, file: String, line: UInt) {
        lock.lock(); defer { lock.unlock() }
        self.resolver = resolver
    }

    func resolver<D>(dependency: D.Type) -> Resolver {
        LinkedRegistrations.applyOnce()
        lock.lock(); defer { lock.unlock() }
        guard let resolver else {
            fatalError("No @AutoRegister is linked for the LinkedFactory<\(D.self)> declared at \(file):\(line). Add `@AutoRegister(<the factory>)` to a function in a module this program links.")
        }
        return resolver
    }
}
