// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "MenuDictionary",
    platforms: [.macOS(.v26)],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1"),
    ],
    targets: [
        .executableTarget(
            name: "MenuDictionary",
            dependencies: [.product(name: "Sparkle", package: "Sparkle")],
            resources: [.copy("Resources/Tabler"), .copy("Resources/Brands")],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(name: "MenuDictionaryTests", dependencies: ["MenuDictionary"]),
    ]
)
