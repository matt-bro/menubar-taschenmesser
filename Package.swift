// swift-tools-version:6.4
import PackageDescription

var targets: [Target] = [
    .target(name: "TaschenmesserCore"),
    .testTarget(name: "TaschenmesserCoreTests", dependencies: ["TaschenmesserCore"]),
]

#if os(macOS)
targets.append(.executableTarget(name: "Taschenmesser", dependencies: ["TaschenmesserCore"],
                                 swiftSettings: [.defaultIsolation(MainActor.self)]))
#endif

let package = Package(
    name: "Taschenmesser",
    platforms: [.macOS(.v27)],
    targets: targets
)
