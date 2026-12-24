// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AlexmoneyCore",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [.library(name: "AlexmoneyCore", targets: ["AlexmoneyCore"])],
    targets: [
        .target(name: "AlexmoneyCore"),
        .testTarget(name: "AlexmoneyCoreTests", dependencies: ["AlexmoneyCore"]),
    ],
    swiftLanguageModes: [.v5]
)
