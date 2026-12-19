// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "PlantCore",
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [.library(name: "PlantCore", targets: ["PlantCore"])],
    targets: [
        .target(name: "PlantCore"),
        .testTarget(name: "PlantCoreTests", dependencies: ["PlantCore"])
    ]
)
