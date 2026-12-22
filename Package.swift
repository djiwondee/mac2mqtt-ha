// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Mac2MQTTDaemon",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(
            name: "mac2mqtt-had",
            targets: ["Mac2MQTTDaemon"]
        ),
        .executable(
            name: "mac2mqtt-ha",
            targets: ["Mac2MQTTControl"]
        ),
        .library(
            name: "Mac2MQTTNowPlaying",
            type: .dynamic,
            targets: ["Mac2MQTTNowPlaying"]
        )
    ],
    dependencies: [
        .package(url: "https://github.com/emqx/CocoaMQTT.git", from: "2.1.8"),
        .package(url: "https://github.com/jpsim/Yams.git", from: "5.1.3")
    ],
    targets: [
        .executableTarget(
            name: "Mac2MQTTDaemon",
            dependencies: [
                "CocoaMQTT",
                "Yams",
                "Mac2MQTTCore",
                "Mac2MQTTKeychain"
            ],
            exclude: ["Info.plist"],
            // Der Dienst hat kein Bundle; ohne diese Angaben beendet macOS ihn beim Zugriff auf die Kamera.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-sectcreate", "-Xlinker", "__TEXT", "-Xlinker", "__info_plist",
                                           "-Xlinker", "\(Context.packageDirectory)/Sources/Mac2MQTTDaemon/Info.plist"])]
        ),
        .plugin(
            name: "VersionPlugin",
            capability: .buildTool()
        ),
        .target(
            name: "Mac2MQTTCore",
            plugins: ["VersionPlugin"]
        ),
        .testTarget(
            name: "Mac2MQTTCoreTests",
            dependencies: ["Mac2MQTTCore", "Yams"]
        ),
        .target(
            name: "Mac2MQTTKeychain",
            dependencies: ["Mac2MQTTCore"]
        ),
        .target(
            name: "Mac2MQTTNowPlaying",
            linkerSettings: [.linkedFramework("Foundation")]
        ),
        .executableTarget(
            name: "Mac2MQTTControl",
            dependencies: [
                "Yams",
                "Mac2MQTTCore",
                "Mac2MQTTKeychain"
            ]
        )
    ]
)
