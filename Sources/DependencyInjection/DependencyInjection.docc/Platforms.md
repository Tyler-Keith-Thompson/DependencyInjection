# Platforms

Where the package builds, and what differs between platforms.

## Overview

The package needs Swift 6.4 or later. CI builds and tests it on Linux and Windows, and builds it for WebAssembly.

| Platform | Minimum | In CI |
|---|---|---|
| iOS | 17 | |
| macOS | 13 | |
| watchOS | 10 | |
| tvOS | 17 | |
| Linux | | Builds and runs the tests |
| Windows | | Builds and runs the tests, except the macro expansion tests |
| WebAssembly (`wasm32-unknown-wasi`, single-threaded) | | Builds, debug and release |

Other platforms, such as Android, aren't built in CI. On Windows the macro expansion tests (`DependencyInjectionMacrosTests`) are left out of the package, because their swift-macro-testing dependency doesn't compile there. The macros themselves build, and the other tests use them.

To build for WebAssembly, install the Swift SDK for WebAssembly that matches your compiler's release, then pass it to SwiftPM:

```sh
swift build --swift-sdk swift-6.4.3-RELEASE_wasm
```

## Differences between platforms

The API is the same on every platform. In debug builds on Apple platforms, a closure passed to `DispatchQueue.async` or `DispatchQueue.asyncAfter` also runs with the container that was current when it was scheduled. A test container therefore covers dispatched work too, and ``BestEffortLeakedResolutionBehavior`` can catch a dispatched resolution that runs after the test ends. On Linux, Windows and WebAssembly, and in release builds, only tasks carry the current container (see <doc:ContextPropagation>).
