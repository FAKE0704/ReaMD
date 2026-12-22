// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MarkReaderCore",
    // 不写的话按工具版本的最低系统算，FileHandle 这类 API 会提示不可用
    platforms: [.macOS(.v11), .iOS(.v14)],
    products: [.library(name: "MarkReaderCore", targets: ["MarkReaderCore"])],
    dependencies: [
        .package(url: "https://github.com/swiftlang/swift-markdown.git", from: "0.9.0"),
    ],
    targets: [
        .target(name: "MarkReaderCore", dependencies: [
            .product(name: "Markdown", package: "swift-markdown"),
        ]),
        .testTarget(name: "MarkReaderCoreTests", dependencies: ["MarkReaderCore"]),
    ]
)
