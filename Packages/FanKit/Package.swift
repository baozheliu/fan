// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "FanKit",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "FanDomain", targets: ["FanDomain"]),
        .library(name: "FanBLE", targets: ["FanBLE"]),
        .library(name: "FanPersistence", targets: ["FanPersistence"]),
        .library(name: "FanDesignSystem", targets: ["FanDesignSystem"]),
        .library(name: "FanFeatures", targets: ["FanFeatures"]),
    ],
    targets: [
        // 1. Pure Domain Layer (Zero CoreBluetooth / SwiftUI / SwiftData dependencies)
        .target(
            name: "FanDomain",
            dependencies: []
        ),

        // 2. BLE Protocol, Actor Scheduler, CoreBluetooth & Mock Transports
        .target(
            name: "FanBLE",
            dependencies: ["FanDomain"]
        ),

        // 3. Local Persistence (SwiftData + UserDefaults behind Sendable DTO boundaries)
        .target(
            name: "FanPersistence",
            dependencies: ["FanDomain"]
        ),

        // 4. Shared Design System (Theme, Tokens, Reusable SwiftUI Components)
        .target(
            name: "FanDesignSystem",
            dependencies: ["FanDomain"]
        ),

        // 5. Vertical Feature Modules & AppStore
        .target(
            name: "FanFeatures",
            dependencies: [
                "FanDomain",
                "FanPersistence",
                "FanDesignSystem",
            ]
        ),

        // Unit Tests (Swift Testing)
        .testTarget(
            name: "FanDomainTests",
            dependencies: ["FanDomain"]
        ),
        .testTarget(
            name: "FanBLETests",
            dependencies: ["FanBLE", "FanDomain", "FanFeatures"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
