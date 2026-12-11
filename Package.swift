// swift-tools-version:5.10
import PackageDescription
let package = Package(
    name: "CAD3D",
    platforms: [.macOS(.v13)],
    targets: [.executableTarget(name: "CAD3D", path: "Sources/CAD3D")]
)
