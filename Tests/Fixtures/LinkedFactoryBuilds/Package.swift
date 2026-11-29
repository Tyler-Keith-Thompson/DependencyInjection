// swift-tools-version: 6.4
// Programs that link a @LazyRegister declaration with zero, one and two @AutoRegister.
// Scripts/check-linked-factory-builds.sh builds each: only `Linked` may build.
import PackageDescription

let package = Package(
    name: "LinkedFactoryBuilds",
    platforms: [.iOS(.v17), .macOS(.v13), .watchOS(.v10), .tvOS(.v17)],
    dependencies: [.package(name: "DependencyInjection", path: "../../..")],
    targets: [
        .target(name: "Declaration", dependencies: [.product(name: "DependencyInjection", package: "DependencyInjection")]),
        .target(name: "Registration", dependencies: ["Declaration", .product(name: "DependencyInjection", package: "DependencyInjection")]),
        .target(name: "SecondRegistration", dependencies: ["Declaration", .product(name: "DependencyInjection", package: "DependencyInjection")]),
        .executableTarget(name: "Linked", dependencies: ["Declaration", "Registration"]),
        .executableTarget(name: "MissingRegistration", dependencies: ["Declaration"]),
        .executableTarget(name: "DuplicateRegistration", dependencies: ["Declaration", "Registration", "SecondRegistration"]),
    ],
    swiftLanguageModes: [.version("6")]
)
