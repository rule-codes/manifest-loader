// swift-tools-version: 6.4

import PackageDescription

let package = Package(
    name: "manifest-loader",
    platforms: [
        .macOS(.v27),
        .iOS(.v27),
        .tvOS(.v27),
        .watchOS(.v27),
        .visionOS(.v27),
    ],
    products: [
        .library(name: "Manifest Loader", targets: ["Manifest Loader"])
    ],
    dependencies: [
        .package(url: "https://github.com/rule-codes/manifest", branch: "main", traits: ["Parser"]),
        .package(url: "https://github.com/rule-codes/environment", branch: "main"),
        .package(url: "https://github.com/rule-codes/file-system", branch: "main"),
        .package(url: "https://github.com/rule-codes/json", branch: "main"),
        .package(url: "https://github.com/rule-codes/process", branch: "main"),
        .package(url: "https://github.com/rule-codes/iso-9899", branch: "main", traits: ["String"]),
        .package(url: "https://github.com/rule-codes/path", branch: "main"),
    ],
    targets: [
        .target(
            name: "Manifest Loader",
            dependencies: [
                .product(name: "Manifest", package: "manifest"),
                .product(name: "Environment", package: "environment"),
                .product(name: "File System", package: "file-system"),
                .product(name: "JSON", package: "json"),
                .product(name: "Process", package: "process"),
                .product(name: "ISO 9899 String", package: "iso-9899"),
            ]
        ),
        .testTarget(
            name: "Manifest Loader Tests",
            dependencies: [
                .target(name: "Manifest Loader"),
                .product(name: "File System", package: "file-system"),
                .product(name: "JSON", package: "json"),
                .product(name: "Path", package: "path"),
                .product(name: "Process", package: "process"),
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)

for target in package.targets where ![.system, .binary, .plugin, .macro].contains(target.type) {
    target.swiftSettings =
        (target.swiftSettings ?? []) + [
            .strictMemorySafety(),
            .enableUpcomingFeature("ExistentialAny"),
            .enableUpcomingFeature("InternalImportsByDefault"),
            .enableUpcomingFeature("MemberImportVisibility"),
            .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
            .enableUpcomingFeature("InferIsolatedConformances"),
            .enableExperimentalFeature("Lifetimes"),
            .treatAllWarnings(as: .error),
        ]
}
