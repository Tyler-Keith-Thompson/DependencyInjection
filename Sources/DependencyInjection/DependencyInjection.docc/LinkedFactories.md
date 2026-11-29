# Linked factories

Declare a factory in one module and supply its production resolver from another, with the build failing when the registration is missing.

## Overview

Sometimes the module that declares a dependency can't build it: a feature module declares `any Analytics` but only the app knows which implementation to use. The usual workaround is a placeholder that crashes if nothing replaces it at launch:

```swift
extension Container {
    static let analytics = Factory<any Analytics> { fatalError("register me") }
}
```

A linked factory replaces the placeholder with a declaration, and the launch-time registration with a function anywhere in the program:

```swift
// FeatureModule
extension Container {
    @LazyRegister public static var analytics: SyncFactory<any Analytics>
}

// AppModule
import DependencyInjection
import FeatureModule

@AutoRegister(Container.analytics)
func makeAnalytics() -> any Analytics { FirebaseAnalytics() }
```

Nothing has to call `makeAnalytics()`. Linking `AppModule` into the program is the registration.

## What the build checks

- **A missing registration fails to link.** A program that links `FeatureModule` but no `@AutoRegister(Container.analytics)` stops at the link step, naming the factory:

  ```
  Undefined symbols for architecture arm64:
    "_DependencyInjection.AutoRegister(analytics)", referenced from: ...
  ```

  On Linux: `undefined reference to 'DependencyInjection.AutoRegister(analytics)'`.
- **A second registration fails to link** with `duplicate symbol` (Linux: `multiple definition of`).
- **The function must return the factory's dependency type.** `makeAnalytics()` may return a concrete type that converts to it, such as `FirebaseAnalytics` for `any Analytics`.
- **Its effects must fit the factory.** A `throws` function needs `SyncThrowingFactory` or `AsyncThrowingFactory`, and an `async` one needs `AsyncFactory` or `AsyncThrowingFactory`. A sync function can supply any of them.

## The four factory variants

The declared type picks the variant, and `@LazyRegister(scope:)` takes the usual scopes:

```swift
extension Container {
    @LazyRegister public static var logger: SyncFactory<any Logger>
    @LazyRegister(scope: .cached) public static var config: SyncThrowingFactory<Config>
    @LazyRegister public static var session: AsyncFactory<any Session>
    @LazyRegister(scope: .shared) public static var database: AsyncThrowingFactory<any Database>
}
```

`@LazyRegister` needs `static var` with the factory type written out. A macro can't give a `let` its value. The property is computed and returns the same factory every time.

## In tests

A linked factory behaves like any other factory once the program is linked:

- In ``withTestContainer(defaults:unregisteredBehavior:leakedResolutionBehavior:file:line:function:operation:)``, an unregistered linked factory stops, as any factory does. The `@AutoRegister` resolver is only used after ``SyncFactory/useProduction()`` or ``SyncFactory/useParentContainer()``.
- `register { }` in a test or nested container overrides it as usual.

**Every program that links the declaring module needs a registration, test bundles included.** A test target for `FeatureModule` alone fails to link until it has one. Give it one in the test target:

```swift
// FeatureModuleTests
@AutoRegister(Container.analytics)
func testAnalytics() -> any Analytics { NoOpAnalytics() }
```

A test target that also links `AppModule` gets its registration and mustn't declare another.

## Restrictions

- `@AutoRegister` goes on a **free function at file scope** with no parameters. It can be `private`. A static or instance method is refused: the registration is written beside the function, and inside a type its symbol takes the type's access, which can hide it from the declaring module in an optimized build.
- `@AutoRegister` can't be generic or isolated to the main actor.
- The symbol is named after the property alone (`analytics`). Two linked factories with the same property name, in different types or modules of one program, collide as a duplicate. Give them different names.
- **Linking:** the declaring module's reference to the symbol is what pulls the registering object file into the link, so static archives linked on demand work without `-force_load`. A declaring module built as a **dynamic library** has an undefined symbol of its own, which Apple's linker refuses by default. Link it statically, which is SwiftPM's default for libraries, or define its registration in the same dynamic library. Two registrations in two different dynamic libraries aren't caught as duplicates.
