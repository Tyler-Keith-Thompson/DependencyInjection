# Injection macros

Inject dependencies into properties with `@Injected`, `@ConstructorInjected` and `@LazyInjected`.

## Overview

Each macro accepts all four factory types, and the property's type follows from the factory:

| Factory | Property type |
|---|---|
| ``SyncFactory`` | `T` |
| ``SyncThrowingFactory`` | `Result<T, any Error>` |
| ``AsyncFactory`` | `Task<T, Never>` |
| ``AsyncThrowingFactory`` | `Task<T, any Error>` |

```swift
@Injected(Container.config) var config: Result<Config, any Error>
@Injected(Container.session) var session: Task<URLSession, Never>

func fetch() async throws {
    let config = try config.get()
    let session = await session.value
    // ...
}
```

## Resolve on every read: @Injected

```swift
class FeatureViewModel {
    @Injected(Container.logger) var logger: Logger
}
```

Each read of `logger` resolves the factory again. Use it when you want the latest registration every time, or with a `.cached` or `.shared` factory, where resolving again is a cache hit.

## Resolve once at init: @ConstructorInjected

```swift
class PaymentProcessor {
    @ConstructorInjected(Container.gateway) var gateway: PaymentGateway
}
```

The dependency resolves when the owning object is created, and the object keeps that value for its whole life. For async factories the task starts at init and is cancelled in `deinit`.

### Read the value in init

The macro turns `gateway` into a computed property backed by a private stored resolver named `_gateway`. Reading `gateway` goes through `self`, so `init` can't read it until every stored property is set. To seed another stored property from the dependency, read `_gateway.wrappedValue` instead. `_gateway` has an initial value, so it has already resolved when the body of `init` runs:

```swift
struct SettingsView: View {
    @ConstructorInjected(Container.unitPreference) var unitPreference: UnitPreference
    @State private var unit: TemperatureUnit

    init() {
        _unit = State(initialValue: _unitPreference.wrappedValue.unit)
    }
}
```

`_name.wrappedValue` has the declared type: the value for a sync factory, a `Result` for a sync-throwing one, and a `Task` for an async one. It is the same value the property returns, so an override registered in a test container is what `init` sees. The same form works with a parameterized factory, `@ConstructorInjected(Container.forecast, city)`. `_name` is `private`, so only code inside the type can read it.

## Resolve on first read: @LazyInjected

```swift
class ReportGenerator {
    @LazyInjected(Container.formatter) var formatter: DateFormatter
}
```

Nothing resolves until the property is first read. After that the object keeps the value, and reads are thread-safe.

Which container it resolves in depends on the factory:

- Sync and sync-throwing factories resolve at the first read, in whatever ``Container/current`` is at that read. That need not be the container the object was created in.
- Async and async-throwing factories start a `Task` at init. The task inherits the creating context, so it resolves in the container that was current at init. The first read only stores the task; awaiting `.value` waits for the result.

So an object created in one container and first read somewhere else (a SwiftUI `.task`, a callback, a `Task.detached`) gets its sync `@LazyInjected` dependencies from wherever the read happens. In the middle of a test, that can be the default container. If an object may be first used outside the context that created it, use `@ConstructorInjected`, or do the first read inside ``withContainer(_:operation:)``:

```swift
let container = Container.current
let generator = ReportGenerator()

Task.detached {
    withContainer(container) {
        _ = generator.formatter // resolves in `container`
    }
}
```

## The projected value

Each macro exposes its factory through `$`:

```swift
class MyService {
    @Injected(Container.logger) var logger: Logger

    func swapLogger() {
        $logger.register { FileLogger() }
    }
}
```

## Choosing a macro

| Macro | Resolves | Later reads | Keeps the value |
|---|---|---|---|
| `@Injected` | On every read | Resolve again | No |
| `@ConstructorInjected` | When the object is created | Return the stored value | Yes |
| `@LazyInjected` | Sync: on the first read, in the container current then. Async: at init, in the creating container | Return the stored value | Yes, after the first read |

## Types that inject each other

If two types inject each other with macros, give their factories explicit types:

```swift
static let a: SyncFactory<A> = Factory { A() }
```

Without them, the compiler reports "circular reference expanding peer macros". If the two really do resolve each other at run time, see <doc:DependencyCycles>.

## In an @Observable class

Put the injection macro first and `@ObservationIgnored` after it:

```swift
@Observable
final class FeatureModel {
    @ConstructorInjected(Container.service) @ObservationIgnored private var service: Service
    var items: [Item] = []
}
```

This works for `@Injected`, `@LazyInjected` and `@ConstructorInjected`. The other two orders don't compile:

- Without `@ObservationIgnored`, `@Observable` tracks the property, and the storage and accessors it adds clash with the macro's ("invalid redeclaration", "produced an unexpected 'init' accessor").
- With `@ObservationIgnored` first, the compiler reports "expansion of macro 'ObservationIgnored()' produced an unexpected getter".

Observation doesn't track the injected property. Changes to the rest of the class are tracked as usual.
