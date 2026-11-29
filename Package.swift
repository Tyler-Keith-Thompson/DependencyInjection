// swift-tools-version: 6.4
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription
import CompilerPluginSupport

let package = Package(
    name: "DependencyInjection",
    platforms: [
        // DI-16 spike: LinkerSets 0.0.35 declares macOS 15 / iOS 18 / watchOS 11 / tvOS 18, above
        // this package's floor (macOS 13 / iOS 17 / watchOS 10 / tvOS 17). Raised on this branch only.
        .iOS(.v18),
        .macOS(.v15),
        .watchOS(.v11),
        .tvOS(.v18),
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
        .package(url: "https://github.com/Tyler-Keith-Thompson/LinkerSets", from: "0.0.35"),
    ],
    targets: [
        // Macro implementation that performs the source transformations.
        .macro(
            name: "DependencyInjectionMacros",
            dependencies: [
                .product(name: "SwiftSyntax", package: "swift-syntax"),
                .product(name: "SwiftSyntaxMacros", package: "swift-syntax"),
                .product(name: "SwiftDiagnostics", package: "swift-syntax"),
                .product(name: "SwiftCompilerPlugin", package: "swift-syntax"),
                .product(name: "LinkerSetsMacroSupport", package: "LinkerSets"),
            ]
        ),
        .target(
            name: "DependencyInjection",
            dependencies: [
                "DependencyInjectionMacros",
                "DispatchInterpose",
                .product(name: "Atomics", package: "swift-atomics"),
                .product(name: "ServiceContextModule", package: "swift-service-context"),
                .product(name: "LinkerSetsRuntime", package: "LinkerSets"),
            ]
        ),
        // DI-16 spike: the issue's ModuleA / ModuleB call site, as two modules the tests link.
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
        .testTarget(name: "DependencyInjectionMacrosTests",
                   dependencies: [
                    "DependencyInjectionMacros",
                    .product(name: "MacroTesting", package: "swift-macro-testing"),
                   ]
        ),
    ],
    swiftLanguageModes: [.version("6")]
)
