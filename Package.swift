// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "YerAc",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "YerAc", targets: ["YerAc"])],
    dependencies: [.package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1")],
    targets: [
        .target(name: "YerAcCore"),
        .executableTarget(name: "YerAc", dependencies: ["YerAcCore", .product(name: "Sparkle", package: "Sparkle")],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]),
        .testTarget(name: "YerAcCoreTests", dependencies: ["YerAcCore"])
    ],
    swiftLanguageVersions: [.v5]
)
