# DI-16 spike: declare a factory in ModuleA, register it from ModuleB at link time

Prototype on the unmerged branch `spike/DI-16-linked-factories` (65a5aa6); this report is also there. LinkerSets 0.0.35, Swift 6.4.2 (Xcode 27.2) and `swift:6.4` on Linux.

## Answer

Yes. With LinkerSets, ModuleA can declare a factory with no resolver at all, and ModuleB can
supply it with a macro on a function. Nothing has to be called at launch, and the
`Factory { fatalError() }` placeholder goes away:

```swift
// ModuleA
extension Container {
    public static let myThing: SyncFactory<any MyProtocol> = LinkedFactory()
}

// ModuleB
import DependencyInjection
import ModuleA

@AutoRegister(Container.myThing)
func register() -> any MyProtocol { MyThing() }
```

The prototype builds and passes on macOS (debug and release) and on Linux (debug and release).
It isn't mergeable as it is: LinkerSets requires macOS 15 / iOS 18 / watchOS 11 / tvOS 18, which
is above this package's floor (see "Platforms").

## What it guarantees, and when

| Mistake | Caught |
|---|---|
| The function returns the wrong type, or has effects the factory can't take (a `throws` function for a `SyncFactory`) | Compile time, in ModuleB: `LinkedRegistration`'s initializers are typed per factory variant |
| The function takes parameters, is generic, or has no return type | Compile time, as a diagnostic from `@AutoRegister` |
| Two `@AutoRegister` for one factory in one module | Compile time (duplicate symbol) |
| Two `@AutoRegister` for one factory in two modules of one image | Link time: `duplicate symbol '_$dependencyinjection_autoregister_…'`, checked by adding a second registration in another file of ModuleB |
| Two `@AutoRegister` for one factory across dylibs or `dlopen` | Run time, on the first resolution: `fatalError` naming both sites |
| No module registers the factory | Run time, on the factory's first production resolution: `fatalError` naming the `LinkedFactory()` declaration's file and line |
| `@AutoRegister` names an ordinary `Factory { }` | Run time, on the first resolution |

A missing registration can't be found at compile time, because ModuleA can't see ModuleB.
The link-time alternative also falls short. ModuleA would have to reference an undefined symbol
that ModuleB defines (`@_silgen_name` with no body), and then ModuleA's own test target, and any
dynamic framework of it, would fail to link without ModuleB. That would break the reason for
splitting the modules in the first place. I reasoned this through but didn't build it.

## When registrations apply

- The first time any factory resolves (each variant's `callAsFunction` calls
  `LinkedRegistrations.applyOnce()`), the program reads every `"dilr"` record once and hands each
  `LinkedFactory` its resolver. A `static let` initializer does the read, so Swift runs it
  exactly once, even when the first resolutions race. After that, the check is a `swift_once`
  fast path.
- A registration supplies the factory's **production resolver**. It's process-wide and set once,
  and it isn't stored in any container. Container registration stacks, scopes and caches work
  the same as for any other factory:
  - `register { }` in a nested or test container still overrides it.
  - In `withTestContainer`, an unregistered linked factory still stops (D3). ModuleB's resolver
    is used only after `useProduction()` or `useParentContainer()`.
  - `.cached` and `.shared` cache per container, as before.
- This differs slightly from the issue's wording: the registration doesn't go into a container.
  The only thing that reads it is the production resolver, so applying it before the first
  resolution gives the same result, and test isolation (N5) is untouched.
  `concurrentTestContainersStayIsolated` covers this: 50 iterations of two concurrent test
  containers and a nested container on the same linked factories. One registers mocks, one uses
  `useProduction()`, and the nested container reads ModuleB's resolver. Each sees only its own
  values.

## Factory variants

All four are supported, through `LinkedFactory()` overloads chosen by the declared type and
`@AutoRegister` overloads per factory type:

| ModuleA declares | ModuleB writes |
|---|---|
| `SyncFactory<D> = LinkedFactory()` | `func f() -> D` |
| `SyncThrowingFactory<D> = LinkedFactory(scope: .cached)` | `func f() throws -> D` |
| `AsyncFactory<D> = LinkedFactory()` | `func f() async -> D` (a sync function works too) |
| `AsyncThrowingFactory<D> = LinkedFactory(scope: .shared)` | `static func f() async throws -> D` in a type |

What doesn't work:
- A `@MainActor` registration function. The record's closure is nonisolated, so the compiler
  refuses it.
- Instance methods. On swift-syntax ≥ 600 the macro refuses them with a diagnostic. On 509/510
  (what this package resolves today) the compiler refuses them inside the expansion.
- Generic functions.

## The issue's exact call site

`@lazyRegister public static let myThing: Factory<MyProtocol>` can't be written:
- `Factory` is a function, not a type. The types are `SyncFactory` and the other variants.
- A macro can't give a `let` an initializer. A peer macro can't add one, and an accessor macro
  only goes on a `var`.

The prototype uses `= LinkedFactory()` instead. It's an ordinary call, needs no macro, keeps the
`let`, and the declared type picks the variant. An `@LazyRegister static var` with
accessor and peer macros could get closer to the issue's spelling. I rejected it because it
adds a macro and turns the constant into a computed `var` for no gain.

## Platforms

The commands I ran:

| Platform | Command | Result |
|---|---|---|
| macOS 27.2 SDK, arm64, debug | `xcrun swift test` | 121 + 33 tests pass. `TestContainerTests.concurrentWithTestContainer_RaceConditionFixed` failed in 1 run of 5 (see below) |
| macOS, release | `xcrun swift test -c release --filter LinkedFactoryTests` | 6/6 pass, so the records survive dead stripping |
| Linux `swift:6.4`, debug | `docker run … swift:6.4 swift test --use-integrated-swift-driver` | full suite passes. `--filter "LinkedFactoryTests\|AutoRegisterMacroTests"` 9/9, exit tests included |
| Linux `swift:6.4`, release | `swift test -c release --use-integrated-swift-driver --filter LinkedFactoryTests` | 6/6 pass |
| Apple floor (iOS 17 / macOS 13 / watchOS 10 / tvOS 17) | `xcrun swift build` with the current platforms | **Doesn't resolve**: "The package product 'LinkerSetsRuntime-product' requires minimum platform version 15.0 for the macOS platform". The branch raises the platforms to get past it |

The charter says CI runs on swift:6.1.2, but the workflows and tools-version now use 6.4 (DI-14).
I tested against 6.4.

The cause of the floor problem: LinkerSets declares macOS 15 / iOS 18 / watchOS 11 / tvOS 18, and
its Mach-O reader uses `Synchronization.Mutex` (`LinkerSetSection+MachO.swift`), which needs
those OS versions. Nothing else in `LinkerSetsRuntime` is newer than DI's floor. Records are
plain `@section`/`@used` data and need no OS support. So LinkerSets can most likely lower its
floor by replacing that `Mutex` with an `os_unfair_lock` or `pthread_mutex`. I filed that on
LinkerSets' board as LS-35. N8 rules out lowering DI's floor; raising it isn't covered and is the owner's call.

The flake: `concurrentWithTestContainer_RaceConditionFixed` reads the process-wide
`Container.default.fatalErrorOnResolve`, so any other suite's `withTestContainer` that's still
open when it reads can fail it. The new concurrency test opens 100 of them and makes that more
likely. This existed before the spike. Filed as DI-17.

## Dependencies and N4

- **New dependency: LinkerSets** (the owner's own package, from 0.0.35). Under the charter's Rules
  it needs the owner's sign-off as a non-Apple runtime dependency.
  - `DependencyInjection` depends on `LinkerSetsRuntime`, which has no macros and no swift-syntax.
  - The `DependencyInjectionMacros` plugin depends on `LinkerSetsMacroSupport`.
  - Users never depend on LinkerSets' own plugin. `@AutoRegister` expands to
    `#_dependencyInjectionRecord`, DI's own record macro, which forwards to `LinkerSetRecordMacro`.
- **Re-export:** `DependencyInjection` has to `@_exported import LinkerSetsRuntime`, because the
  expansion names `LinkerSetsRuntime.LinkerSetRecord` in users' files. As a result, `LinkerSet`,
  `LinkerSetKind` and `LinkerSetRecord` become visible to every importer.
- **swift-syntax range:** LinkerSets allows 509..<605, and this package allows 509..<700. Together
  they're capped at 605.
- **N4 holds.** No new product. `@AutoRegister` (four overloads) and `#_dependencyInjectionRecord`
  are macro declarations in `DependencyInjection`, like `@Injected`, and their implementations
  live in the existing `DependencyInjectionMacros` plugin. The new public types are
  `LinkedFactory(scope:)` (four overloads) and `LinkedRegistration`, whose initializers are public
  only so the expansion can call them. It follows the pattern of `InjectedResolver`.
- **Kind:** `"dilr"` = `0x6469_6C72`.

## What's on the branch (`spike/DI-16-linked-factories`)

- `Sources/DependencyInjection/LinkedFactory.swift` holds the runtime: `LinkedFactory`,
  `LinkedRegistration`, `LinkedRegistrations` and `LinkedResolverSlot`.
- `Sources/DependencyInjectionMacros/AutoRegisterMacro.swift` holds the macro and the record
  macro. The declarations are at the end of `Sources/DependencyInjection/Macros.swift`.
- `Factory.swift`: each `callAsFunction` calls `LinkedRegistrations.applyOnce()`.
- `Tests/LinkedFactoryExamples/ModuleA` and `ModuleB` are the issue's two modules, as package
  targets that only the tests link.
- `Tests/DependencyInjectionTests/LinkedFactoryTests.swift` doesn't import ModuleB. ModuleB's
  records reach the program only because it's linked.
- `Tests/DependencyInjectionMacrosTests/AutoRegisterMacroTests.swift` pins the expansions and one
  diagnostic.
- `Package.swift` raises the platforms (spike only) and adds LinkerSets and the example targets.

## Recommendation: adopt with changes

The mechanism works on Linux and Apple, in debug and release, for all four variants, and test
isolation is untouched. It replaces a run-time placeholder with compile-time type checking and
link-time duplicate detection. A missing registration becomes a clear run-time error instead of
an anonymous `fatalError()`. Before merging:

1. **Platform floor.** LinkerSets supports macOS 13 / iOS 17 / watchOS 10 / tvOS 17 (LS-35,
   filed), or the owner decides to raise DI's floor. Without one of the two, it can't merge.
2. **Sign-off on LinkerSets** as a dependency, and on re-exporting `LinkerSetsRuntime`.
3. **Polish.**
   - Make the duplicate-key symbol readable instead of hex.
   - Read the swift-syntax 600 lexical context when it's available, so instance members get a
     diagnostic. That means raising the resolved swift-syntax, which is 510 today.
   - Document the linking caveat: a static archive pulled on demand needs `-force_load` or
     `--whole-archive` for a module that only registers.
   - Add README and DocC sections.
   - Decide whether `@AutoRegister` on an ordinary `Factory { }` should be a compile-time error.
     That needs a distinct factory type, which the `@Injected` family would then have to accept.
