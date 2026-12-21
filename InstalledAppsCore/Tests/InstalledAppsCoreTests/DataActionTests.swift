//
//  DataActionTests.swift
//  Vallum
//

import XCTest
import ZIPFoundation
@testable import InstalledAppsCore

final class DataActionTests: XCTestCase {
	private var _root: URL!
	private var _container: URL!
	private var _group: URL!
	private var _backups: URL!
	private var _outside: URL!

	override func setUpWithError() throws {
		let fm = FileManager.default
		_root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
		_container = _root.appendingPathComponent("Container")
		_group = _root.appendingPathComponent("Group")
		_backups = _root.appendingPathComponent("Backups")
		_outside = _root.appendingPathComponent("Outside")
		try _write("doc", "Documents/notes.txt")
		try _write("cache", "Library/Caches/blob.bin")
		try _write("pref", "Library/Preferences/app.plist")
		try _write("temp", "tmp/scratch")
		try _write("system", "SystemData/keep")
		try _write("meta", ".com.apple.mobile_container_manager.metadata.plist")
		try _writeFile("shared", at: _group.appendingPathComponent("Library/shared.txt"))
		try _writeFile("outside", at: _outside.appendingPathComponent("target.txt"))
		try fm.createDirectory(at: _backups, withIntermediateDirectories: true)
	}

	override func tearDownWithError() throws {
		try? FileManager.default.removeItem(at: _root)
	}

	// MARK: Helpers

	private func _write(_ text: String, _ relative: String) throws {
		try _writeFile(text, at: _container.appendingPathComponent(relative))
	}

	private func _writeFile(_ text: String, at url: URL) throws {
		try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
		try Data(text.utf8).write(to: url)
	}

	private func _read(_ relative: String, in base: URL? = nil) -> String? {
		let url = (base ?? _container).appendingPathComponent(relative)
		return (try? Data(contentsOf: url)).map { String(decoding: $0, as: UTF8.self) }
	}

	private func _children(_ relative: String) -> [String] {
		(try? FileManager.default.contentsOfDirectory(atPath: _container.appendingPathComponent(relative).path)) ?? []
	}

	private var _sources: [BackupSource] {
		[BackupSource(url: _container, archiveName: "Data"), BackupSource(url: _group, archiveName: "Groups/group.com.example.app")]
	}

	/// Every file under a folder with its contents, for comparing whole trees
	private func _snapshot(_ base: URL) -> [String: String] {
		var files: [String: String] = [:]
		guard let enumerator = FileManager.default.enumerator(atPath: base.path) else { return files }
		while let relative = enumerator.nextObject() as? String {
			if (enumerator.fileAttributes?[.type] as? FileAttributeType) == .typeRegular {
				files[relative] = _read(relative, in: base)
			}
		}
		return files
	}

	private func _makeArchive(_ entries: [(String, String)]) throws -> URL {
		let url = _root.appendingPathComponent("\(UUID().uuidString).zip")
		let archive = try Archive(url: url, accessMode: .create)
		for (path, text) in entries {
			let data = Data(text.utf8)
			try archive.addEntry(with: path, type: .file, uncompressedSize: Int64(data.count), provider: { position, size in
				data.subdata(in: Int(position)..<Int(position) + size)
			})
		}
		return url
	}

	// MARK: Clearing

	func test_clearCachesEmptiesCachesAndTmpOnly() throws {
		try AppDataActions.clearCaches(in: _container)
		XCTAssertEqual(_children("Library/Caches"), [])
		XCTAssertEqual(_children("tmp"), [])
		XCTAssertEqual(_read("Documents/notes.txt"), "doc")
		XCTAssertEqual(_read("Library/Preferences/app.plist"), "pref")
	}

	func test_clearAllDataEmptiesDocumentsLibraryTmpButKeepsTheFolders() throws {
		try AppDataActions.clearAllData(in: _container)
		XCTAssertEqual(_children("Documents"), [])
		XCTAssertEqual(_children("Library"), [])
		XCTAssertEqual(_children("tmp"), [])
		var isFolder: ObjCBool = false
		for folder in ["Documents", "Library", "tmp"] {
			XCTAssertTrue(FileManager.default.fileExists(atPath: _container.appendingPathComponent(folder).path, isDirectory: &isFolder))
			XCTAssertTrue(isFolder.boolValue)
		}
	}

	func test_clearAllDataLeavesOtherTopLevelItemsAlone() throws {
		try AppDataActions.clearAllData(in: _container)
		XCTAssertEqual(_read("SystemData/keep"), "system")
		XCTAssertEqual(_read(".com.apple.mobile_container_manager.metadata.plist"), "meta")
	}

	func test_clearAllDataLeavesSymlinkTargetsAlone() throws {
		let fm = FileManager.default
		try fm.createSymbolicLink(at: _container.appendingPathComponent("Documents/link.txt"), withDestinationURL: _outside.appendingPathComponent("target.txt"))
		try fm.createSymbolicLink(at: _container.appendingPathComponent("Library/folderlink"), withDestinationURL: _outside)
		try AppDataActions.clearAllData(in: _container)
		XCTAssertEqual(_children("Documents"), [])
		XCTAssertEqual(_children("Library"), [])
		XCTAssertEqual(_read("target.txt", in: _outside), "outside")
	}

	// MARK: Links planted by the app
	
	func test_clearCachesSkipsLinkedLibrary() throws {
		let fm = FileManager.default
		try _writeFile("keep me", at: _outside.appendingPathComponent("Library/Caches/precious.txt"))
		try fm.removeItem(at: _container.appendingPathComponent("Library"))
		try fm.createSymbolicLink(at: _container.appendingPathComponent("Library"), withDestinationURL: _outside.appendingPathComponent("Library"))
		try? AppDataActions.clearCaches(in: _container)
		XCTAssertEqual(_read("Library/Caches/precious.txt", in: _outside), "keep me")
	}
	
	func test_clearAllDataSkipsLinkedDocuments() throws {
		let fm = FileManager.default
		try fm.removeItem(at: _container.appendingPathComponent("Documents"))
		try fm.createSymbolicLink(at: _container.appendingPathComponent("Documents"), withDestinationURL: _outside)
		try? AppDataActions.clearAllData(in: _container)
		XCTAssertEqual(_read("target.txt", in: _outside), "outside")
	}
	
	func test_backupRejectsUnsafeBundleID() {
		for bundleID in ["../escape", "a/b", "..", "", "."] {
			XCTAssertThrowsError(try AppDataActions.backup(_sources, bundleID: bundleID, to: _backups, date: Date()), bundleID)
		}
		XCTAssertFalse(FileManager.default.fileExists(atPath: _root.appendingPathComponent("escape").path))
	}
	
	// MARK: Backup and restore

	func test_backupNameUsesBundleIDAndDate() throws {
		let date = Date(timeIntervalSince1970: 1_800_000_000)
		let url = try AppDataActions.backup(_sources, bundleID: "com.example.app", to: _backups, date: date)
		let formatter = DateFormatter()
		formatter.locale = Locale(identifier: "en_US_POSIX")
		formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
		XCTAssertEqual(url, _backups.appendingPathComponent("com.example.app").appendingPathComponent("\(formatter.string(from: date)).zip"))
		XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
	}

	func test_backupRestoreRoundTrip() throws {
		let originalData = _snapshot(_container)
		let originalGroup = _snapshot(_group)
		let backup = try AppDataActions.backup(_sources, bundleID: "com.example.app", to: _backups, date: Date())

		try _write("changed", "Documents/notes.txt")
		try _write("new", "Documents/added.txt")
		try FileManager.default.removeItem(at: _container.appendingPathComponent("Library/Preferences/app.plist"))
		try _writeFile("changed", at: _group.appendingPathComponent("Library/shared.txt"))

		_ = try AppDataActions.restore(backup, into: _sources, safetyDirectory: _backups, date: Date())
		XCTAssertEqual(_snapshot(_container), originalData)
		XCTAssertEqual(_snapshot(_group), originalGroup)
	}

	func test_backupSkipsVanishedFiles() throws {
		try FileManager.default.createSymbolicLink(atPath: _container.appendingPathComponent("Documents/dangling").path, withDestinationPath: "/nonexistent/target")
		XCTAssertNoThrow(try AppDataActions.backup(_sources, bundleID: "com.example.app", to: _backups, date: Date()))
	}

	func test_backupDoesNotFollowSymlinks() throws {
		try FileManager.default.createSymbolicLink(at: _container.appendingPathComponent("Library/folderlink"), withDestinationURL: _outside)
		let url = try AppDataActions.backup(_sources, bundleID: "com.example.app", to: _backups, date: Date())
		let archive = try Archive(url: url, accessMode: .read)
		XCTAssertFalse(archive.contains { $0.path.contains("target.txt") })
	}

	func test_restoreMakesSafetyBackupFirst() throws {
		let backup = try AppDataActions.backup(_sources, bundleID: "com.example.app", to: _backups, date: Date(timeIntervalSince1970: 1_000))
		try _write("before restore", "Documents/notes.txt")
		let safety = try AppDataActions.restore(backup, into: _sources, safetyDirectory: _backups, date: Date(timeIntervalSince1970: 2_000))
		XCTAssertTrue(FileManager.default.fileExists(atPath: safety.path))
		XCTAssertNotEqual(safety, backup)
		let archive = try Archive(url: safety, accessMode: .read)
		let entry = try XCTUnwrap(archive["Data/Documents/notes.txt"])
		var contents = Data()
		_ = try archive.extract(entry, consumer: { contents.append($0) })
		XCTAssertEqual(String(decoding: contents, as: UTF8.self), "before restore")
	}

	func test_restoreRollsBackOnFailure() throws {
		let before = _snapshot(_container)
		// A file and then a file inside it: the second can never be written
		let broken = try _makeArchive([("Data/Documents/notes.txt", "restored"), ("Data/Documents/notes.txt/inner.txt", "impossible")])
		XCTAssertThrowsError(try AppDataActions.restore(broken, into: _sources, safetyDirectory: _backups, date: Date()))
		XCTAssertEqual(_snapshot(_container), before)
	}

	func test_groupNamesInBackup() throws {
		let backup = try AppDataActions.backup(_sources, bundleID: "com.example.app", to: _backups, date: Date())
		XCTAssertEqual(try AppDataActions.groupNames(in: backup), ["Groups/group.com.example.app"])
	}
	
	func test_restoreOfBackupWithMissingGroupSaysWhichGroup() throws {
		let backup = try AppDataActions.backup(_sources, bundleID: "com.example.app", to: _backups, date: Date())
		let before = _snapshot(_container)
		let dataOnly = [BackupSource(url: _container, archiveName: "Data")]
		XCTAssertThrowsError(try AppDataActions.restore(backup, into: dataOnly, safetyDirectory: _backups, date: Date())) { error in
			guard case AppDataActionError.groupNotIncluded(let name) = error else {
				return XCTFail("expected groupNotIncluded, got \(error)")
			}
			XCTAssertEqual(name, "Groups/group.com.example.app")
		}
		XCTAssertEqual(_snapshot(_container), before)
	}
	
	func test_restoreRejectsEntriesOutsideTheSources() throws {
		let before = _snapshot(_container)
		let escaping = try _makeArchive([("Data/Documents/ok.txt", "fine"), ("Data/../escape.txt", "escaped")])
		XCTAssertThrowsError(try AppDataActions.restore(escaping, into: _sources, safetyDirectory: _backups, date: Date()))
		XCTAssertFalse(FileManager.default.fileExists(atPath: _root.appendingPathComponent("escape.txt").path))
		XCTAssertEqual(_snapshot(_container), before)
	}
}
