// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "BeepScout",
  platforms: [.macOS(.v15)],
  products: [
    .executable(name: "beep-scout", targets: ["BeepScout"]),
    .executable(name: "beep-scout-checks", targets: ["BeepScoutChecks"]),
  ],
  targets: [
    .target(name: "BeepScoutCore"),
    .executableTarget(
      name: "BeepScout", dependencies: ["BeepScoutCore"],
      linkerSettings: [.linkedFramework("AppKit"), .linkedFramework("CoreAudio")]),
    .executableTarget(name: "BeepScoutChecks", dependencies: ["BeepScoutCore"]),
  ]
)
