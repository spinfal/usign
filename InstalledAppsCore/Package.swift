// swift-tools-version:5.9
import PackageDescription

let package = Package(
	name: "InstalledAppsCore",
	platforms: [.iOS(.v16), .macOS(.v13)],
	products: [
		.library(name: "InstalledAppsCore", targets: ["InstalledAppsCore"]),
	],
	dependencies: [
		.package(url: "https://github.com/weichsel/ZIPFoundation", .upToNextMinor(from: "0.9.19")),
	],
	targets: [
		.target(
			name: "InstalledAppsCore",
			dependencies: [.product(name: "ZIPFoundation", package: "ZIPFoundation")]
		),
		.testTarget(
			name: "InstalledAppsCoreTests",
			dependencies: ["InstalledAppsCore"]
		),
	]
)
