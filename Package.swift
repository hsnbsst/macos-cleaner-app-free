// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "YerAc",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "YerAc", targets: ["YerAc"])],
    targets: [
        .target(name: "YerAcCore"),
        .executableTarget(name: "YerAc", dependencies: ["YerAcCore"]),
        .testTarget(name: "YerAcCoreTests", dependencies: ["YerAcCore"])
    ],
    swiftLanguageVersions: [.v5]
)
