// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "NotchPress",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/sindresorhus/KeyboardShortcuts", from: "1.9.4"),
    ],
    targets: [
        // Shared models. No networking, no UI.
        .target(name: "NPCore"),
        // WordPress REST client: discovery, posts, media, terms, Jetpack features.
        .target(name: "NPWordPress", dependencies: ["NPCore"]),
        // Sign-in: WordPress.com OAuth, Application Passwords, Keychain.
        .target(name: "NPAuth", dependencies: ["NPCore"]),
        // Block markup, link previews, and capture classification.
        .target(name: "NPContent", dependencies: ["NPCore"]),
        // Bring-your-own AI providers and the MCP server.
        .target(name: "NPAI", dependencies: ["NPCore"]),
        // Finding a blog's fediverse accounts and following them. No UI.
        .target(name: "NPFediverse", dependencies: ["NPCore"]),
        .executableTarget(
            name: "NotchPress",
            dependencies: [
                "NPCore", "NPWordPress", "NPAuth", "NPContent", "NPAI", "NPFediverse",
                .product(name: "KeyboardShortcuts", package: "KeyboardShortcuts"),
            ],
            // App code runs on the main thread unless marked otherwise.
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(name: "NPCoreTests", dependencies: ["NPCore"]),
        .testTarget(name: "NPWordPressTests", dependencies: ["NPWordPress"]),
        .testTarget(name: "NPAuthTests", dependencies: ["NPAuth"]),
        .testTarget(name: "NPContentTests", dependencies: ["NPContent"]),
        .testTarget(name: "NPAITests", dependencies: ["NPAI"]),
        .testTarget(name: "NPFediverseTests", dependencies: ["NPFediverse"]),
        // App-level models that live in the executable target.
        .testTarget(name: "NotchPressTests", dependencies: ["NotchPress"]),
        // Talks to a real WordPress site. Skipped unless NP_E2E_SITE is set; see the file header.
        .testTarget(name: "IntegrationTests", dependencies: ["NPCore", "NPWordPress", "NPAuth", "NPContent"]),
    ]
)
