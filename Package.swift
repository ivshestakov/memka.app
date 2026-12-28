// swift-tools-version: 6.0
// Memka: захват «что кому напомнить» по хоткею + дешборд людей и чек-листов.
import PackageDescription

let package = Package(
    name: "Memka",
    platforms: [.macOS(.v15), .iOS(.v18), .watchOS(.v11)],
    products: [
        .library(name: "MemkaCore", targets: ["MemkaCore"]),
        .library(name: "MemkaCloud", targets: ["MemkaCloud"]),
    ],
    dependencies: [.package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.0")],
    targets: [
        // Модели, хранилище, разбор фраз. Без AppKit — тестируется `swift test`.
        .target(name: "MemkaCore", path: "Sources/MemkaCore"),
        // Общий список через iCloud: обёртка над CKSyncEngine. Слияние — в MemkaCore/Sync.
        .target(name: "MemkaCloud", dependencies: ["MemkaCore"], path: "Sources/MemkaCloud"),
        // Приложение в строке меню. Swift 5: C-колбэки Carbon/CGEventTap и AppKit без лишних аннотаций.
        .executableTarget(
            name: "Memka",
            dependencies: ["MemkaCore", "MemkaCloud", .product(name: "Sparkle", package: "Sparkle")],
            path: "Sources/Memka",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(name: "MemkaCloudTests", dependencies: ["MemkaCloud"], path: "Tests/MemkaCloudTests"),
        .testTarget(name: "MemkaCoreTests", dependencies: ["MemkaCore"], path: "Tests/MemkaCoreTests"),
    ]
)
