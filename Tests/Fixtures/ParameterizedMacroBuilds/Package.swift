// swift-tools-version: 6.4
// Programs that misuse an injection macro on a parameterized factory, or cache by a parameter
// that isn't Hashable.
// Scripts/check-parameterized-macro-builds.sh builds each: only `Correct` may build, and each of
// the others must fail with a diagnostic that names the problem.
import PackageDescription

let package = Package(
    name: "ParameterizedMacroBuilds",
    platforms: [.iOS(.v17), .macOS(.v13), .watchOS(.v10), .tvOS(.v17)],
    dependencies: [.package(name: "DependencyInjection", path: "../../..")],
    targets: [
        .target(name: "Declaration", dependencies: [.product(name: "DependencyInjection", package: "DependencyInjection")]),
        .target(name: "Correct", dependencies: ["Declaration", .product(name: "DependencyInjection", package: "DependencyInjection")]),
        .target(name: "MissingParameter", dependencies: ["Declaration", .product(name: "DependencyInjection", package: "DependencyInjection")]),
        .target(name: "MistypedParameter", dependencies: ["Declaration", .product(name: "DependencyInjection", package: "DependencyInjection")]),
        .target(name: "CachedUnhashableParameter", dependencies: ["Declaration", .product(name: "DependencyInjection", package: "DependencyInjection")]),
        .target(name: "SharedUnhashableParameter", dependencies: ["Declaration", .product(name: "DependencyInjection", package: "DependencyInjection")]),
    ],
    swiftLanguageModes: [.version("6")]
)
