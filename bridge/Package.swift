// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "SendpointBridge",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "SendpointBridge", type: .dynamic, targets: ["SendpointBridge"]),
    ],
    dependencies: [],
    targets: [
        .target(
            name: "SendpointBridge",
            dependencies: [],
            linkerSettings: [
                .unsafeFlags(["-Xlinker", "-install_name", "-Xlinker", "@rpath/libSendpointBridge.dylib"])
            ]
        ),
    ]
)
