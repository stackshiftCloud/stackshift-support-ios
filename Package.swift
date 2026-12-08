// swift-tools-version: 6.0
import PackageDescription
let package = Package(
    name: "StackshiftSupport",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [
        .library(name: "StackshiftSupport", targets: ["StackshiftSupport"]),
        .library(name: "StackshiftSupportCalls", targets: ["StackshiftSupportCalls"])
    ],
    dependencies: [.package(url: "https://github.com/stasel/WebRTC.git", exact: "158.0.0")],
    targets: [
        .target(name: "StackshiftSupport"),
        .testTarget(name: "StackshiftSupportTests", dependencies: ["StackshiftSupport"]),
        .target(
            name: "StackshiftSupportCalls",
            dependencies: ["StackshiftSupport", .product(name: "WebRTC", package: "WebRTC")],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(name: "StackshiftSupportCallsTests", dependencies: ["StackshiftSupportCalls"])
    ]
)
