// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MarkReaderCore",
    products: [.library(name: "MarkReaderCore", targets: ["MarkReaderCore"])],
    targets: [
        .target(name: "MarkReaderCore"),
        .testTarget(name: "MarkReaderCoreTests", dependencies: ["MarkReaderCore"]),
    ]
)
