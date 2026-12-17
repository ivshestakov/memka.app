// swift-tools-version: 6.0
// Memka: захват «что кому напомнить» по хоткею + дешборд людей и чек-листов.
import PackageDescription

let package = Package(
    name: "Memka",
    platforms: [.macOS(.v15)],
    targets: [
        // Модели, хранилище, (позже) разбор фраз. Без AppKit — тестируется `swift test`.
        .target(name: "MemkaCore", path: "Sources/MemkaCore"),
        // Приложение в строке меню. Swift 5: C-колбэки Carbon/CGEventTap и AppKit без лишних аннотаций.
        .executableTarget(
            name: "Memka",
            dependencies: ["MemkaCore"],
            path: "Sources/Memka",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(name: "MemkaCoreTests", dependencies: ["MemkaCore"], path: "Tests/MemkaCoreTests"),
    ]
)
