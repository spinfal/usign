//
//  ListTests.swift
//  Vallum
//

import XCTest
@testable import InstalledAppsCore

final class ListTests: XCTestCase {
	private var _root: URL!

	override func setUpWithError() throws {
		_root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
		try FileManager.default.createDirectory(at: _root, withIntermediateDirectories: true)
	}

	override func tearDownWithError() throws {
		// Give back permissions removed by a test so the folder can be deleted
		if let enumerator = FileManager.default.enumerator(atPath: _root.path) {
			while let relative = enumerator.nextObject() as? String {
				chmod(_root.appendingPathComponent(relative).path, 0o755)
			}
		}
		try? FileManager.default.removeItem(at: _root)
	}

	private func _container(_ name: String, identifier: String?) throws -> URL {
		let url = _root.appendingPathComponent(name)
		try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
		if let identifier {
			let plist = ["MCMMetadataIdentifier": identifier]
			let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
			try data.write(to: url.appendingPathComponent(".com.apple.mobile_container_manager.metadata.plist"))
		}
		return url
	}

	private func _write(_ bytes: Int, to url: URL) throws {
		try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
		try Data(repeating: 7, count: bytes).write(to: url)
	}

	// MARK: Metadata

	func test_metadataReadsIdentifier() throws {
		let url = try _container("A", identifier: "com.example.app")
		XCTAssertEqual(ContainerMetadata(containerURL: url)?.identifier, "com.example.app")
		XCTAssertEqual(ContainerMetadata(containerURL: url)?.containerURL, url)
	}

	func test_metadataMissingPlistIsNil() throws {
		let url = try _container("B", identifier: nil)
		XCTAssertNil(ContainerMetadata(containerURL: url))
	}

	// MARK: List

	func test_listUsesNamesAndMarksSystemApps() throws {
		let example = ContainerMetadata(containerURL: try _container("A", identifier: "com.example.app"))!
		let safari = ContainerMetadata(containerURL: try _container("B", identifier: "com.apple.mobilesafari"))!
		let apps = buildInstalledApps(dataContainers: [example, safari], groupContainers: [], names: ["com.example.app": "Example", "com.apple.mobilesafari": "Safari"])
		XCTAssertEqual(apps.map(\.bundleID), ["com.example.app", "com.apple.mobilesafari"])
		XCTAssertEqual(apps.first { $0.bundleID == "com.example.app" }?.name, "Example")
		XCTAssertEqual(apps.first { $0.bundleID == "com.apple.mobilesafari" }?.isSystem, true)
		XCTAssertEqual(apps.first { $0.bundleID == "com.example.app" }?.isSystem, false)
		XCTAssertEqual(apps.first { $0.bundleID == "com.example.app" }?.dataContainer, example.containerURL)
	}

	func test_appsWithoutNameSortAfterNamedOnesByBundleID() throws {
		let named = ContainerMetadata(containerURL: try _container("A", identifier: "com.z.named"))!
		let second = ContainerMetadata(containerURL: try _container("B", identifier: "com.b.unnamed"))!
		let first = ContainerMetadata(containerURL: try _container("C", identifier: "com.a.unnamed"))!
		let apps = buildInstalledApps(dataContainers: [second, named, first], groupContainers: [], names: ["com.z.named": "Zed"])
		XCTAssertEqual(apps.map(\.bundleID), ["com.z.named", "com.a.unnamed", "com.b.unnamed"])
	}

	func test_listAttachesRelatedGroups() throws {
		let app = ContainerMetadata(containerURL: try _container("A", identifier: "com.example.app"))!
		let group = ContainerMetadata(containerURL: try _container("G", identifier: "group.com.example.app"))!
		let other = ContainerMetadata(containerURL: try _container("H", identifier: "group.com.other"))!
		let apps = buildInstalledApps(dataContainers: [app], groupContainers: [group, other], names: [:])
		XCTAssertEqual(apps.first?.relatedGroups, [group.containerURL])
	}

	func test_relatedGroups() {
		XCTAssertEqual(
			relatedGroupIdentifiers(for: "com.example.app", in: ["group.com.example.app", "group.com.example.app.shared", "group.com.example", "group.com.other"]),
			["group.com.example.app", "group.com.example.app.shared", "group.com.example"]
		)
	}

	// MARK: Sizes

	func test_sizerCountsNestedFiles() throws {
		try _write(10_000, to: _root.appendingPathComponent("Documents/a.bin"))
		try _write(20_000, to: _root.appendingPathComponent("Library/Caches/deep/b.bin"))
		let size = try DirectorySizer.allocatedSize(of: _root, isCancelled: { false })
		XCTAssertGreaterThanOrEqual(size, 30_000)
	}

	func test_sizerDoesNotFollowSymlinks() throws {
		let outside = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".bin")
		try _write(2_000_000, to: outside)
		defer { try? FileManager.default.removeItem(at: outside) }
		try _write(1_000, to: _root.appendingPathComponent("Documents/small.bin"))
		try FileManager.default.createSymbolicLink(at: _root.appendingPathComponent("Documents/link.bin"), withDestinationURL: outside)
		try FileManager.default.createSymbolicLink(at: _root.appendingPathComponent("folderlink"), withDestinationURL: outside.deletingLastPathComponent())
		let size = try DirectorySizer.allocatedSize(of: _root, isCancelled: { false })
		XCTAssertLessThan(size, 1_000_000)
	}

	func test_sizerSkipsUnreadableEntries() throws {
		try _write(1_000, to: _root.appendingPathComponent("Documents/readable.bin"))
		let locked = _root.appendingPathComponent("Locked")
		try _write(1_000, to: locked.appendingPathComponent("inside.bin"))
		chmod(locked.path, 0o000)
		try FileManager.default.createSymbolicLink(atPath: _root.appendingPathComponent("dangling").path, withDestinationPath: "/nonexistent/target")
		XCTAssertNoThrow(try DirectorySizer.allocatedSize(of: _root, isCancelled: { false }))
	}

	func test_sizerStopsWhenCancelled() throws {
		for index in 0..<20 {
			try _write(100, to: _root.appendingPathComponent("Documents/\(index).bin"))
		}
		var checks = 0
		XCTAssertThrowsError(try DirectorySizer.allocatedSize(of: _root, isCancelled: {
			checks += 1
			return checks > 1
		})) { error in
			XCTAssertTrue(error is CancellationError)
		}
	}
}
