// swift-tools-version:5.10
import PackageDescription
let package = Package(
    name: "Vertex3D",
    platforms: [.macOS(.v13)],
    targets: [.executableTarget(name: "Vertex3D", path: "Sources/Vertex3D")]
)
