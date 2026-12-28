// swift-tools-version: 5.10
import PackageDescription

let package = Package(
  name: "quick-translator",
  platforms: [.macOS(.v14)],
  products: [.executable(name: "quick-translator", targets: ["QuickTranslator"])],
  targets: [
    .executableTarget(name: "QuickTranslator"),
    .testTarget(name: "QuickTranslatorTests", dependencies: ["QuickTranslator"]),
  ]
)
