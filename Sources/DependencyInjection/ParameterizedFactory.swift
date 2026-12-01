//
//  ParameterizedFactory.swift
//  DependencyInjection
//
//  Created by Tyler Thompson on 11/28/26.
//

import Foundation

// A parameterized factory is built on a plain factory of the same effect kind whose dependency
// is the resolver itself, a `(Parameter) -> Dependency` closure. Resolving looks that closure up
// exactly as a plain factory resolves its value: registrations, nested containers, test
// containers, unregistered and leaked-resolution behavior, `useProduction()` and
// `useParentContainer()` all apply to it unchanged. The closure is then called with the
// parameter under the factory's scope.
//
// Scopes: `.unique` calls the closure every time. `.cached` and `.shared` keep one scope (and so
// one cache) per distinct parameter value, so a cached value is keyed by (cache home, parameter),
// where the cache home is `Container.cacheHome(for:)` of the closure factory: two parameters never
// share a value, every container in the app shares one value per parameter unless it overrides
// the factory, and a test container still never reads a value cached outside it. Async dedup is
// keyed the same way: concurrent callers reaching one cache home with equal parameters share one
// resolver run, while different parameters run independently. Registering a resolver clears the
// registering container's cached value for every parameter. A cache holds one
// entry per parameter value it has seen, for the life of the factory, so use `.cached` and
// `.shared` with parameters drawn from a small set (configurations, not request IDs).

/// Keeps one scope per parameter value, cloned from the scope the factory was declared with.
///
/// Only a `Hashable` parameter can key a cache, so a factory whose parameter isn't `Hashable` is
/// created `.unique` and never stores a scope per parameter.
final class ParameterScopes<Parameter>: @unchecked Sendable {
    private let lock = NSLock()
    private let template: Scope
    private let key: ((Parameter) -> AnyHashable)?
    private var scopes = [AnyHashable: Scope]()

    init(template: Scope) where Parameter: Hashable {
        self.template = template
        key = { AnyHashable($0) }
    }

    init(unique: UniqueScope) {
        template = unique
        key = nil
    }

    var scope: Scope { template }

    func scope(for parameter: Parameter) -> Scope {
        guard let key else { return template }
        switch template {
        case is CachedScope, is SharedScope:
            let key = key(parameter)
            lock.lock()
            defer { lock.unlock() }
            if let scope = scopes[key] { return scope }
            let scope: Scope = template is CachedScope ? CachedScope() : SharedScope()
            scopes[key] = scope
            return scope
        default:
            return template
        }
    }

    /// Clears the current container's cached value for every parameter.
    func clear() {
        lock.lock()
        let all = Array(scopes.values)
        lock.unlock()
        for scope in all {
            (scope as? ScopeWithCache)?.cache.clear(in: Container.current)
        }
    }
}

/// A factory whose synchronous, non-throwing resolver takes a parameter from the caller.
///
/// Use it when each consumer configures the dependency, for example a client built with the
/// caller's `URLSession`, while tests still mock it through the factory:
///
/// ```swift
/// extension Container {
///     static let client = Factory { (session: URLSession) in Client(session: session) }
/// }
///
/// let client = Container.client(.shared)
///
/// // In a test
/// withTestContainer {
///     Container.client.register { _ in MockClient() }
///     // or: Container.client.useProduction()
/// }
/// ```
///
/// With `.cached` or `.shared`, each distinct parameter value gets its own cached value, so those
/// scopes need a `Hashable` parameter. A `.unique` factory takes any `Sendable` parameter.
public final class ParameterizedSyncFactory<Parameter: Sendable, Dependency>: @unchecked Sendable {
    /// The closure signature used to create the dependency.
    public typealias Resolver = (Parameter) -> Dependency

    let factory: SyncFactory<Resolver>
    let scopes: ParameterScopes<Parameter>

    /// The scope that controls instance lifetime, applied per parameter value.
    public var scope: Scope { scopes.scope }

    init(scope: Scope, resolver: @escaping Resolver) where Parameter: Hashable {
        scopes = ParameterScopes(template: scope)
        factory = SyncFactory(scope: .unique) { resolver }
    }

    init(scope: UniqueScope, resolver: @escaping Resolver) {
        scopes = ParameterScopes(unique: scope)
        factory = SyncFactory(scope: .unique) { resolver }
    }

    /// Resolves the dependency for `parameter` using the current container context.
    public func callAsFunction(_ parameter: Parameter, file: String = #file, line: UInt = #line, function: String = #function) -> Dependency {
        CycleDetection.resolving(factory, file: file, line: line, function: function) {
            let resolver = Container.current.resolve(factory: factory, file: file, line: line, function: function)
            return scopes.scope(for: parameter).resolve(in: Container.current.cacheHome(for: factory)) { resolver(parameter) }
        }
    }

    /// Pushes a new resolver onto the current container's registration stack for this factory.
    ///
    /// Clears the current container's cached values for every parameter.
    public func register(_ resolver: @escaping Resolver) {
        scopes.clear()
        factory.register { resolver }
    }

    /// Removes the most recent resolver override from the current container's registration stack.
    @discardableResult public func popRegistration() -> Self {
        factory.popRegistration()
        return self
    }

    /// Inside a test container, resolves with the production resolver. See ``SyncFactory/useProduction()``.
    @discardableResult public func useProduction() -> Self {
        factory.useProduction()
        return self
    }

    /// Inside a test container, resolves with the enclosing container's registration. See ``SyncFactory/useParentContainer()``.
    @discardableResult public func useParentContainer() -> Self {
        factory.useParentContainer()
        return self
    }

    /// Creates a ``FactoryDefault`` that registers the given resolver when applied to a test container.
    public func testValue(_ resolver: @escaping Resolver) -> FactoryDefault {
        let scopes = scopes
        return factory.testValue({ resolver }, beforeApply: scopes.clear)
    }
}

/// A factory whose synchronous, throwing resolver takes a parameter from the caller.
///
/// Works like ``ParameterizedSyncFactory``, but its resolver can throw.
public final class ParameterizedSyncThrowingFactory<Parameter: Sendable, Dependency>: @unchecked Sendable {
    /// The closure signature used to create the dependency.
    public typealias Resolver = (Parameter) throws -> Dependency

    let factory: SyncThrowingFactory<Resolver>
    let scopes: ParameterScopes<Parameter>

    /// The scope that controls instance lifetime, applied per parameter value.
    public var scope: Scope { scopes.scope }

    init(scope: Scope, resolver: @escaping Resolver) where Parameter: Hashable {
        scopes = ParameterScopes(template: scope)
        factory = SyncThrowingFactory(scope: .unique) { resolver }
    }

    init(scope: UniqueScope, resolver: @escaping Resolver) {
        scopes = ParameterScopes(unique: scope)
        factory = SyncThrowingFactory(scope: .unique) { resolver }
    }

    /// Resolves the dependency for `parameter`, or throws if the resolver fails.
    public func callAsFunction(_ parameter: Parameter, file: String = #file, line: UInt = #line, function: String = #function) throws -> Dependency {
        try CycleDetection.resolving(factory, file: file, line: line, function: function) {
            let resolver = try Container.current.resolve(factory: factory, file: file, line: line, function: function)
            return try scopes.scope(for: parameter).resolve(in: Container.current.cacheHome(for: factory)) { try resolver(parameter) }
        }
    }

    /// Pushes a new resolver onto the current container's registration stack for this factory.
    ///
    /// Clears the current container's cached values for every parameter.
    public func register(_ resolver: @escaping Resolver) {
        scopes.clear()
        factory.register { resolver }
    }

    /// Removes the most recent resolver override from the current container's registration stack.
    @discardableResult public func popRegistration() -> Self {
        factory.popRegistration()
        return self
    }

    /// Inside a test container, resolves with the production resolver. See ``SyncThrowingFactory/useProduction()``.
    @discardableResult public func useProduction() -> Self {
        factory.useProduction()
        return self
    }

    /// Inside a test container, resolves with the enclosing container's registration. See ``SyncThrowingFactory/useParentContainer()``.
    @discardableResult public func useParentContainer() -> Self {
        factory.useParentContainer()
        return self
    }

    /// Creates a ``FactoryDefault`` that registers the given resolver when applied to a test container.
    public func testValue(_ resolver: @escaping Resolver) -> FactoryDefault {
        let scopes = scopes
        return factory.testValue({ resolver }, beforeApply: scopes.clear)
    }
}

/// A factory whose asynchronous, non-throwing resolver takes a parameter from the caller.
///
/// Works like ``ParameterizedSyncFactory``, but its resolver is `async`. With `.cached` or
/// `.shared`, concurrent resolutions with equal parameters in one container share one run.
public final class ParameterizedAsyncFactory<Parameter: Sendable, Dependency: Sendable>: @unchecked Sendable {
    /// The closure signature used to create the dependency.
    public typealias Resolver = @Sendable (Parameter) async -> Dependency

    let factory: AsyncFactory<Resolver>
    let scopes: ParameterScopes<Parameter>

    /// The scope that controls instance lifetime, applied per parameter value.
    public var scope: Scope { scopes.scope }

    init(scope: Scope, resolver: @escaping Resolver) where Parameter: Hashable {
        scopes = ParameterScopes(template: scope)
        factory = AsyncFactory(scope: .unique) { resolver }
    }

    init(scope: UniqueScope, resolver: @escaping Resolver) {
        scopes = ParameterScopes(unique: scope)
        factory = AsyncFactory(scope: .unique) { resolver }
    }

    /// Resolves the dependency for `parameter` asynchronously.
    public func callAsFunction(_ parameter: Parameter, file: String = #file, line: UInt = #line, function: String = #function) async -> Dependency {
        await CycleDetection.resolving(factory, file: file, line: line, function: function) {
            let resolver = await Container.current.resolve(factory: factory, file: file, line: line, function: function)
            return await scopes.scope(for: parameter).resolve(in: Container.current.cacheHome(for: factory)) { await resolver(parameter) }
        }
    }

    /// Pushes a new resolver onto the current container's registration stack for this factory.
    ///
    /// Clears the current container's cached values for every parameter.
    public func register(_ resolver: @escaping Resolver) {
        scopes.clear()
        factory.register { resolver }
    }

    /// Removes the most recent resolver override from the current container's registration stack.
    @discardableResult public func popRegistration() -> Self {
        factory.popRegistration()
        return self
    }

    /// Inside a test container, resolves with the production resolver. See ``AsyncFactory/useProduction()``.
    @discardableResult public func useProduction() -> Self {
        factory.useProduction()
        return self
    }

    /// Inside a test container, resolves with the enclosing container's registration. See ``AsyncFactory/useParentContainer()``.
    @discardableResult public func useParentContainer() -> Self {
        factory.useParentContainer()
        return self
    }

    /// Creates a ``FactoryDefault`` that registers the given resolver when applied to a test container.
    public func testValue(_ resolver: @escaping Resolver) -> FactoryDefault {
        let scopes = scopes
        return factory.testValue({ resolver }, beforeApply: scopes.clear)
    }
}

/// A factory whose asynchronous, throwing resolver takes a parameter from the caller.
///
/// Works like ``ParameterizedAsyncFactory``, but its resolver can throw.
public final class ParameterizedAsyncThrowingFactory<Parameter: Sendable, Dependency: Sendable>: @unchecked Sendable {
    /// The closure signature used to create the dependency.
    public typealias Resolver = @Sendable (Parameter) async throws -> Dependency

    let factory: AsyncThrowingFactory<Resolver>
    let scopes: ParameterScopes<Parameter>

    /// The scope that controls instance lifetime, applied per parameter value.
    public var scope: Scope { scopes.scope }

    init(scope: Scope, resolver: @escaping Resolver) where Parameter: Hashable {
        scopes = ParameterScopes(template: scope)
        factory = AsyncThrowingFactory(scope: .unique) { resolver }
    }

    init(scope: UniqueScope, resolver: @escaping Resolver) {
        scopes = ParameterScopes(unique: scope)
        factory = AsyncThrowingFactory(scope: .unique) { resolver }
    }

    /// Resolves the dependency for `parameter` asynchronously, or throws if the resolver fails.
    public func callAsFunction(_ parameter: Parameter, file: String = #file, line: UInt = #line, function: String = #function) async throws -> Dependency {
        try await CycleDetection.resolving(factory, file: file, line: line, function: function) {
            let resolver = try await Container.current.resolve(factory: factory, file: file, line: line, function: function)
            return try await scopes.scope(for: parameter).resolve(in: Container.current.cacheHome(for: factory)) { try await resolver(parameter) }
        }
    }

    /// Pushes a new resolver onto the current container's registration stack for this factory.
    ///
    /// Clears the current container's cached values for every parameter.
    public func register(_ resolver: @escaping Resolver) {
        scopes.clear()
        factory.register { resolver }
    }

    /// Removes the most recent resolver override from the current container's registration stack.
    @discardableResult public func popRegistration() -> Self {
        factory.popRegistration()
        return self
    }

    /// Inside a test container, resolves with the production resolver. See ``AsyncThrowingFactory/useProduction()``.
    @discardableResult public func useProduction() -> Self {
        factory.useProduction()
        return self
    }

    /// Inside a test container, resolves with the enclosing container's registration. See ``AsyncThrowingFactory/useParentContainer()``.
    @discardableResult public func useParentContainer() -> Self {
        factory.useParentContainer()
        return self
    }

    /// Creates a ``FactoryDefault`` that registers the given resolver when applied to a test container.
    public func testValue(_ resolver: @escaping Resolver) -> FactoryDefault {
        let scopes = scopes
        return factory.testValue({ resolver }, beforeApply: scopes.clear)
    }
}

// Each effect kind has two `Factory` functions. The first takes any scope and needs a `Hashable`
// parameter, because `.cached` and `.shared` key their cache by the parameter. The second takes
// only `UniqueScope` and any `Sendable` parameter. Overload resolution picks the first for a
// `Hashable` parameter, so a non-`Hashable` parameter with `.cached` or `.shared` doesn't compile.

/// Creates a factory whose synchronous resolver takes a parameter from the caller.
///
/// ```swift
/// extension Container {
///     static let client = Factory { (session: URLSession) in Client(session: session) }
/// }
/// let client = Container.client(.shared)
/// ```
///
/// - Parameters:
///   - scope: The lifetime strategy, applied per parameter value. Defaults to ``Scope/unique``.
///     `.cached` and `.shared` keep one value per parameter, keyed by the parameter's hash.
///   - resolver: A closure that creates the dependency from the parameter.
public func Factory<Parameter: Hashable & Sendable, Dependency>(scope: Scope = .unique, resolver: @escaping (Parameter) -> Dependency) -> ParameterizedSyncFactory<Parameter, Dependency> {
    .init(scope: scope, resolver: resolver)
}

/// Creates a `.unique` factory whose synchronous resolver takes a parameter that isn't `Hashable`.
///
/// The resolver runs on every resolution, so nothing is keyed by the parameter. `.cached` and
/// `.shared` need a `Hashable` parameter.
///
/// - Parameters:
///   - scope: ``Scope/unique``, the only scope available without a `Hashable` parameter.
///   - resolver: A closure that creates the dependency from the parameter.
public func Factory<Parameter: Sendable, Dependency>(scope: UniqueScope = .unique, resolver: @escaping (Parameter) -> Dependency) -> ParameterizedSyncFactory<Parameter, Dependency> {
    .init(scope: scope, resolver: resolver)
}

/// Creates a factory whose synchronous, throwing resolver takes a parameter from the caller.
public func Factory<Parameter: Hashable & Sendable, Dependency>(scope: Scope = .unique, resolver: @escaping (Parameter) throws -> Dependency) -> ParameterizedSyncThrowingFactory<Parameter, Dependency> {
    .init(scope: scope, resolver: resolver)
}

/// Creates a `.unique` factory whose synchronous, throwing resolver takes a parameter that isn't `Hashable`.
public func Factory<Parameter: Sendable, Dependency>(scope: UniqueScope = .unique, resolver: @escaping (Parameter) throws -> Dependency) -> ParameterizedSyncThrowingFactory<Parameter, Dependency> {
    .init(scope: scope, resolver: resolver)
}

/// Creates a factory whose asynchronous resolver takes a parameter from the caller.
public func Factory<Parameter: Hashable & Sendable, Dependency: Sendable>(scope: Scope = .unique, resolver: @Sendable @escaping (Parameter) async -> Dependency) -> ParameterizedAsyncFactory<Parameter, Dependency> {
    .init(scope: scope, resolver: resolver)
}

/// Creates a `.unique` factory whose asynchronous resolver takes a parameter that isn't `Hashable`.
public func Factory<Parameter: Sendable, Dependency: Sendable>(scope: UniqueScope = .unique, resolver: @Sendable @escaping (Parameter) async -> Dependency) -> ParameterizedAsyncFactory<Parameter, Dependency> {
    .init(scope: scope, resolver: resolver)
}

/// Creates a factory whose asynchronous, throwing resolver takes a parameter from the caller.
public func Factory<Parameter: Hashable & Sendable, Dependency: Sendable>(scope: Scope = .unique, resolver: @Sendable @escaping (Parameter) async throws -> Dependency) -> ParameterizedAsyncThrowingFactory<Parameter, Dependency> {
    .init(scope: scope, resolver: resolver)
}

/// Creates a `.unique` factory whose asynchronous, throwing resolver takes a parameter that isn't `Hashable`.
public func Factory<Parameter: Sendable, Dependency: Sendable>(scope: UniqueScope = .unique, resolver: @Sendable @escaping (Parameter) async throws -> Dependency) -> ParameterizedAsyncThrowingFactory<Parameter, Dependency> {
    .init(scope: scope, resolver: resolver)
}
