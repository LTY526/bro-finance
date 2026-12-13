// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "bro-finance",
    platforms: [.macOS(.v15), .iOS(.v26)],
    products: [
        .library(name: "Domain", targets: ["Domain"]),
        .library(name: "Application", targets: ["Application"]),
        .library(name: "Infrastructure", targets: ["Infrastructure"])
    ],
    targets: [
        .target(name: "Domain", path: "src/Domain"),
        .target(name: "Application", dependencies: ["Domain"], path: "src/Application"),
        .target(name: "Infrastructure", dependencies: ["Domain", "Application"], path: "src/Infrastructure"),
        .testTarget(name: "DomainTests", dependencies: ["Domain"], path: "tests/DomainTests"),
        .testTarget(name: "ApplicationTests", dependencies: ["Domain", "Application"], path: "tests/ApplicationTests"),
        .testTarget(name: "InfrastructureTests", dependencies: ["Domain", "Application", "Infrastructure"], path: "tests/InfrastructureTests")
    ]
)
