# Parameterized factories

Resolve a dependency that each caller configures, and still mock it through its factory in tests.

## Overview

Some dependencies take a value from whoever asks for them. A REST client built on the caller's `URLSession` is one example. Give the factory's resolver a parameter, and pass the parameter when you resolve:

```swift
extension Container {
    static let client = Factory { (session: URLSession) in RESTClient(session: session) }
}

let client = Container.client(.shared)
```

All four effect kinds are available: the closure can be plain, `throws`, `async` or `async throws`, and you get a ``ParameterizedSyncFactory``, ``ParameterizedSyncThrowingFactory``, ``ParameterizedAsyncFactory`` or ``ParameterizedAsyncThrowingFactory``. The parameter must be `Sendable`, and `Hashable` too if the factory is `.cached` or `.shared` (see <doc:ParameterizedFactories#Scopes-and-caching>). To take several values, use a struct.

## Injecting with the macros

`@Injected`, `@ConstructorInjected` and `@LazyInjected` take the parameter after the factory:

```swift
class WeatherService {
    @ConstructorInjected(Container.client, URLSession.shared) var client: RESTClient
}
```

Each macro resolves when it would for a plain factory: `@Injected` on every read, `@ConstructorInjected` once at init, and `@LazyInjected` on the first read (or, for an async factory, in a task started at init). The declared type follows the factory's effects as usual: `Result<RESTClient, any Error>` for a throwing factory, `Task<RESTClient, Never>` or `Task<RESTClient, any Error>` for an async one.

The parameter is evaluated once, when the object is initialized, like a stored property's initial value. So it can be a literal, a static or a global, but not `self` or another instance property. To configure each instance differently, resolve the factory in `init` instead: `client = Container.client(session)`.

The projected value is the factory itself, so `$client.register { session in MockClient(session: session) }` works as for any factory. Leaving the parameter out, or passing a value of the wrong type, is a compile error: "'ConstructorInjected' is unavailable: this factory takes a parameter", or the usual type mismatch.

## Registering and testing

A registration replaces the whole resolver, so it receives the parameter too:

```swift
withTestContainer {
    Container.client.register { session in MockClient(session: session) }
    let client = Container.client(.shared) // MockClient
}
```

Everything you can do with a plain factory works the same way here. That covers registrations in nested containers, `popRegistration()`, ``ParameterizedSyncFactory/testValue(_:)`` in ``TestDefaults``, unregistered and leaked-resolution behavior, `useProduction()` and `useParentContainer()`:

```swift
withTestContainer {
    Container.client.useProduction()
    let client = Container.client(.shared) // RESTClient
}
```

A library whose own code resolves a parameterized factory, for example in an initializer's default argument, can ship a test double for it so consumers' tests don't each register one. The double's resolver takes the parameter like any other registration:

```swift
// In the library
extension TestDefaults {
    public static let restClient = TestDefaults {
        TestDefault { Container.client.testValue { session in MockClient(session: session) } }
    }
}

// In a consumer's test
withTestContainer(defaults: .restClient) {
    let client = Container.client(.shared) // MockClient
}
```

See <doc:Testing#Shared-test-doubles> for when a shared default fits.

## Scopes and caching

The factory's scope applies to each parameter value on its own:

- `.unique` calls the resolver on every resolution.
- `.cached` and `.shared` keep a separate cached value for each distinct parameter, compared with `==`. Two parameters never share a value. Each value lives where a plain factory's would (see <doc:CoreConcepts#Where-a-cached-instance-lives>): with no overrides, every container in the app gets the same value for a given parameter. Test containers stay isolated as with plain factories: a test container never reads a value cached outside it, and parallel test containers never see each other's values.
- For the async variants, concurrent resolutions of one cached value with equal parameters share a single run of the resolver. Different parameters run independently.

Registering a resolver clears the registering container's cached values for every parameter.

The factory keeps an entry for each parameter value it has cached, for as long as the factory exists. Use `.cached` and `.shared` with parameters from a small set, such as a handful of configurations, rather than values that change per request.

### Parameters that aren't Hashable

`.cached` and `.shared` look up the cached value by the parameter, so they need a `Hashable` parameter. A `.unique` factory never looks anything up by the parameter, so any `Sendable` parameter will do, including a struct that holds an existential such as `any Transport`:

```swift
struct ClientConfiguration: Sendable {
    let transport: any Transport
}

extension Container {
    static let client = Factory { (configuration: ClientConfiguration) in RESTClient(configuration) }
}
```

Giving such a parameter to a `.cached` or `.shared` factory is a compile error: "requires that 'ClientConfiguration' conform to 'Hashable'". The same rule applies to `@LazyRegister(scope:)`. Everything else works with a non-`Hashable` parameter: registration, test containers, `@Injected`, `@ConstructorInjected`, `@LazyInjected`, `@LazyRegister` and `@AutoRegister`.
