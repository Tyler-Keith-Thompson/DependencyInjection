# Architecture

How containers, factories, scopes and test containers fit together, and what keeps them thread-safe.

## Components

```
Container                    The resolution context; holds per-factory storage
  |-- Storage<Factory>       LIFO registration stack per factory
  |-- parent: Container?     Parent for hierarchical fallback
  '-- fatalErrorOnResolve    Atomic flag for test leak detection

Factory (Sync|SyncThrowing|Async|AsyncThrowing)
  |-- resolver               The default production closure
  |-- scope                  Lifetime strategy (unique/cached/shared)
  |-- register()             Push an override onto the current container's stack
  |-- popRegistration()      Pop the most recent override
  '-- callAsFunction()       Resolve through Container.current

Scope
  |-- UniqueScope            Always calls the resolver
  |-- CachedScope            Strong cache on the registering container + async task deduplication
  '-- SharedScope            Weak cache on the registering container + async task deduplication

TestContainer (extends Container)
  |-- executingTest           Atomic flag for leak detection window
  |-- unregisteredBehavior    What to do when a factory has no test double
  '-- leakedResolutionBehavior  What to do when resolution escapes test scope

Macros (@Injected, @LazyInjected, @ConstructorInjected)
  '-- Expand to resolver types + computed property + projected value
```

## Resolution

Calling `factory()`, or reading an `@Injected` property:

1. finds the current container through `ServiceContext`, or the default container if none is set;
2. looks in that container's registration stack for the factory;
3. if it finds one, applies the scope: `.unique` creates an instance, and `.cached` and `.shared` check the cache first;
4. if not, moves to the parent container and repeats;
5. if no container has an override, uses the factory's own resolver with its scope.

In a test container with no registration for the factory, the leaked resolution behavior runs if the test's block has already exited, and the unregistered behavior (`fatalError` by default) runs if it hasn't.

## Thread safety

| Mechanism | Where |
|---|---|
| `NSRecursiveLock` | Container storage, registration stacks, scope caches, `@LazyInjected` storage |
| `ManagedAtomic<Bool>` | The default container's crash-on-resolve flag, a test container's executing flag |
| `ManagedAtomic<UInt8>` | Each test container's `useProduction()` / `useParentContainer()` mode |
| `ManagedAtomic<Int>` | Counting concurrent `withTestContainer` entries and exits |
| A global actor | Serializing async `.cached` and `.shared` resolution, so there is never a duplicate task |
| `ServiceContext` (task-local) | Carrying the current container through structured concurrency |

## Caches and containers

The strong and weak caches key their entries by container identity. A resolution reads and writes the entry of one container, the factory's cache home: the nearest container, from the current one up, that registers a resolver for the factory. The search stops at a test container, and otherwise at the root. As a result:

- with no overrides, every container in the app shares the root's entry, whichever resolves first;
- an override's value is cached in the container that registered it and never reaches its parents;
- each `withTestContainer` block gets its own cache entries, so concurrent tests never share a `.cached` instance;
- nothing in a test reads or writes an entry above the test container, `useParentContainer()` included.

Registering a resolver on a `.cached` or `.shared` factory clears the registering container's entry, so the next resolution there uses the new resolver.
