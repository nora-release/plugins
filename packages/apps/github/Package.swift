// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "NoraGitHub", defaultLocalization: "en", platforms: [.macOS(.v15)],
    products: [.executable(name: "PluginHost", targets: ["PluginHost"]), .executable(name: "PluginExtension", targets: ["PluginExtension"])],
    dependencies: [.package(url: "https://github.com/nora-release/plugin-kit.git", exact: "0.26.0"),
        .package(url: "https://github.com/nora-release/Nora.ui.git", exact: "0.5.0"),
        .package(url: "https://github.com/swiftlang/swift-cmark.git", exact: "0.9.0"),
        .package(url: "https://github.com/scinfu/SwiftSoup.git", exact: "2.13.5"),
    ],
    targets: [
        .target(name: "GitHubCore", resources: [.process("Resources")]),
        .target(name: "GitHubUI", dependencies: ["GitHubCore",
            .product(name: "NoraUI", package: "Nora.ui"), .product(name: "ThemeKit", package: "Nora.ui"), .product(name: "Hugeicons", package: "Nora.ui"),
            .product(name: "CodeKit", package: "Nora.ui"),
            .product(name: "cmark-gfm", package: "swift-cmark"), .product(name: "cmark-gfm-extensions", package: "swift-cmark"), .product(name: "SwiftSoup", package: "SwiftSoup")],
            resources: [.process("Resources/en.lproj"), .process("Resources/zh-Hans.lproj")]),
        .executableTarget(name: "PluginHost"),
        .executableTarget(name: "PluginExtension", dependencies: ["GitHubUI", "GitHubCore", .product(name: "NoraPluginKit", package: "plugin-kit")],
            swiftSettings: [.unsafeFlags(["-application-extension"])],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-application_extension", "-Xlinker", "-e", "-Xlinker", "_NSExtensionMain"])]),
        .testTarget(name: "GitHubCoreTests", dependencies: ["GitHubCore"]),
        .testTarget(name: "GitHubUITests", dependencies: ["GitHubUI", "GitHubCore", .product(name: "NoraPluginKit", package: "plugin-kit")]),
    ], swiftLanguageModes: [.v6]
)
