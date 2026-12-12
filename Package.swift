// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "YerAc",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "YerAc", targets: ["YerAc"])],
    dependencies: [.package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1")],
    targets: [
        .target(name: "CSMC", linkerSettings: [.linkedFramework("IOKit")]),
        .target(name: "YerAcCore", dependencies: ["CSMC"]),
        .target(name: "FanIPC"),
        .target(name: "NetworkCore"),
        .executableTarget(name: "YerAcNetworkFilter", dependencies: ["NetworkCore", "FanIPC"]),
        .executableTarget(name: "YerAcFanHelper", dependencies: ["YerAcCore", "FanIPC", "CSMC"]),
        .executableTarget(name: "YerAc", dependencies: ["YerAcCore", "FanIPC", "NetworkCore", .product(name: "Sparkle", package: "Sparkle")],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]),
        .testTarget(name: "YerAcCoreTests", dependencies: ["YerAcCore"]),
        .testTarget(name: "NetworkCoreTests", dependencies: ["NetworkCore"])
    ],
    swiftLanguageVersions: [.v5]
)
