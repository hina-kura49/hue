// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Hue",
    defaultLocalization: "en",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Hue", targets: ["Hue"]),
        .executable(name: "huectl", targets: ["huectl"]),
        .executable(name: "hue-helper", targets: ["hue-helper"]),
        // The screen saver's code; scripts/make-saver.sh wraps it into Hue.saver.
        .library(name: "HueSaver", type: .dynamic, targets: ["HueSaver"]),
    ],
    targets: [
        .target(name: "HueIconFS"),
        .target(name: "HueCore", dependencies: ["HueIconFS"], exclude: ["Localizable.xcstrings"], resources: [.process("Resources")]),
        .executableTarget(name: "hue-helper", dependencies: ["HueIconFS"]),
        .target(name: "HueWidgets", dependencies: ["HueCore"]),
        .executableTarget(name: "Hue", dependencies: ["HueCore", "HueWidgets"]),
        .target(name: "HueSaver", dependencies: ["HueCore", "HueWidgets"], linkerSettings: [.linkedFramework("ScreenSaver")]),
        .executableTarget(name: "huectl", dependencies: ["HueCore", "HueWidgets"]),
        .testTarget(name: "HueCoreTests", dependencies: ["HueCore", "HueIconFS", "HueWidgets"]),
    ],
    swiftLanguageModes: [.v5]
)
