// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "ottno-terminal",
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "TileLayout", targets: ["TileLayout"]),
        .library(name: "Workspace", targets: ["Workspace"]),
        .library(name: "PaneNavigator", targets: ["PaneNavigator"]),
        .library(name: "TerminalKit", targets: ["TerminalKit"]),
        .library(name: "ThemeKit", targets: ["ThemeKit"]),
        .executable(name: "OttnoTerminal", targets: ["OttnoTerminal"]),
        .executable(name: "layout-lab", targets: ["layout-lab"]),
    ],
    dependencies: [
        .package(
            url: "https://github.com/migueldeicaza/SwiftTerm.git",
            revision: "fc9c33a9e9fb3a9eb3db57b3fada7b959fc332f9")
    ],
    targets: [
        .target(name: "TileLayout"),
        .target(name: "Workspace", dependencies: ["TileLayout"]),
        .target(name: "PaneNavigator", dependencies: ["TileLayout"]),
        .target(
            name: "TerminalKit",
            dependencies: [
                "ThemeKit", "PaneNavigator",
                .product(name: "SwiftTerm", package: "SwiftTerm"),
            ]),
        .target(name: "ThemeKit"),
        .executableTarget(
            name: "OttnoTerminal",
            dependencies: [
                "Workspace", "TerminalKit", "ThemeKit", "PaneNavigator",
                .product(name: "SwiftTerm", package: "SwiftTerm"),
            ]),
        .executableTarget(name: "layout-lab", dependencies: ["TileLayout"]),
        .testTarget(
            name: "OttnoTerminalTests",
            dependencies: [
                "TileLayout", "Workspace", "PaneNavigator", "TerminalKit", "ThemeKit",
                "OttnoTerminal",
            ]
        ),
    ]
)
