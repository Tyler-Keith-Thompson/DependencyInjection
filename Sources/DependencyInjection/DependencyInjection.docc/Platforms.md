# Platforms

Where the package builds, and what differs between platforms.

## Overview

The package needs Swift 6.4 or later. CI builds and tests it on Linux, and builds it for WebAssembly.

| Platform | Minimum | In CI |
|---|---|---|
| iOS | 17 | |
| macOS | 13 | |
| watchOS | 10 | |
| tvOS | 17 | |
| Linux | | Builds and runs the tests |
| WebAssembly (`wasm32-unknown-wasi`, single-threaded) | | Builds, debug and release |

Other platforms, such as Windows and Android, aren't built in CI.

To build for WebAssembly, install the Swift SDK for WebAssembly that matches your compiler's release, then pass it to SwiftPM:

```sh
swift build --swift-sdk swift-6.4.3-RELEASE_wasm
```

## Differences between platforms

The API is the same on every platform. In debug builds on Apple platforms, a closure passed to `DispatchQueue.async` or `DispatchQueue.asyncAfter` also runs with the container that was current when it was scheduled. A test container therefore covers dispatched work too, and ``BestEffortLeakedResolutionBehavior`` can catch a dispatched resolution that runs after the test ends. On Linux and WebAssembly, and in release builds, only tasks carry the current container (see <doc:ContextPropagation>).
