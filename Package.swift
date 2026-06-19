// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "PortKiller",
    platforms: [.macOS(.v14)],
    dependencies: [
        // 객체/값 타입 선언적 구성 (devxoul/Then)
        .package(url: "https://github.com/devxoul/Then.git", from: "3.0.0"),
    ],
    targets: [
        .executableTarget(
            name: "PortKiller",
            dependencies: ["Then"],
            path: "Sources"
        ),
    ]
)
