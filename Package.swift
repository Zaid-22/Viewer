// swift-tools-version: 5.9
import PackageDescription
let package = Package(
    name: "Viewer", platforms: [.macOS(.v14)],
    products: [.executable(name: "Viewer", targets: ["Folio"])],
    targets: [
        .executableTarget(name: "Folio", path: "Sources/Folio", linkerSettings: [.linkedLibrary("z")]),
        .testTarget(name: "FolioTests", dependencies: ["Folio"], path: "Tests/FolioTests")
    ]
)
