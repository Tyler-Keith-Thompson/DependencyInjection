// swift-tools-version: 6.4
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription
import CompilerPluginSupport

let package = Package(
    name: "DependencyInjection",
    platforms: [
        .iOS(.v17),
        .macOS(.v13),
        .watchOS(.v10),
        .tvOS(.v17),
    ],
    products: [
        // Products define the executables and libraries a package produces, making them visible to other packages.
        .library(
            name: "DependencyInjection",
            targets: ["DependencyInjection"]),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-service-context", from: "1.0.0"),
        .package(url: "https://github.com/apple/swift-atomics.git", from: "1.2.0"),
        .package(url: "https://github.com/swiftlang/swift-syntax", "509.0.0"..<"700.0.0"),
        .package(url: "https://github.com/pointfreeco/swift-macro-testing.git", from: "0.6.3"),
        .package(url: "https://github.com/apple/swift-docc-plugin", from: "1.0.0"),
    ],
    targets: [
        // Macro implementation that performs the source transformations.
        .macro(
            name: "DependencyInjectionMacros",
            dependencies: [
                .product(name: "SwiftSyntax", package: "swift-syntax"),
                .product(name: "SwiftSyntaxMacros", package: "swift-syntax"),
                .product(name: "SwiftDiagnostics", package: "swift-syntax"),
                .product(name: "SwiftCompilerPlugin", package: "swift-syntax")
            ]
        ),
        .target(
            name: "DependencyInjection",
            dependencies: [
                "DependencyInjectionMacros",
                "DispatchInterpose",
                .product(name: "Atomics", package: "swift-atomics"),
                .product(name: "ServiceContextModule", package: "swift-service-context"),
            ]
        ),
        // The README's ModuleA / ModuleB linked factory example, as two modules only the tests link.
        .target(
            name: "LinkedFactoryExampleA",
            dependencies: ["DependencyInjection"],
            path: "Tests/LinkedFactoryExamples/ModuleA"
        ),
        .target(
            name: "LinkedFactoryExampleB",
            dependencies: ["DependencyInjection", "LinkedFactoryExampleA"],
            path: "Tests/LinkedFactoryExamples/ModuleB"
        ),
        .target(
            name: "DispatchInterpose",
            publicHeadersPath: "Include"
        ),
        .testTarget(
            name: "DependencyInjectionTests",
            dependencies: [
                "DependencyInjection",
                "DependencyInjectionMacros",
                "LinkedFactoryExampleA",
                "LinkedFactoryExampleB",
            ]
        ),
    ],
    swiftLanguageModes: [.version("6")]
)

// The macro expansion tests use swift-macro-testing, which doesn't compile on Windows ("ambiguous
// use of 'init(_:)'" in MacroTesting). The macros still build there and the runtime tests use them.
#if !os(Windows)
package.targets.append(
    .testTarget(name: "DependencyInjectionMacrosTests",
               dependencies: [
                "DependencyInjectionMacros",
                .product(name: "MacroTesting", package: "swift-macro-testing"),
               ]
    )
)
#endif
