//
//  AppDataActions.swift
//  Vallum
//

import Foundation
import ZIPFoundation

/// A folder to back up or restore, and the folder it goes under inside the backup zip
public struct BackupSource: Equatable {
	public let url: URL
	/// "Data" for the app's data folder, "Groups/<group id>" for an App Group
	public let archiveName: String

	public init(url: URL, archiveName: String) {
		self.url = url
		self.archiveName = archiveName
	}
}

public enum AppDataActionError: LocalizedError {
	case unsafeEntry(String)
	case failed(path: String, reason: String)

	public var errorDescription: String? {
		switch self {
		case .unsafeEntry(let path):
			return "The backup contains a path that points outside the app's folders: \(path)"
		case .failed(let path, let reason):
			return "\(path): \(reason)"
		}
	}
}

public enum AppDataActions {
	/// Never cleared, backed up over or restored: iOS's own files in a container
	static let protectedNames: Set<String> = [".com.apple.mobile_container_manager.metadata.plist", "SystemData"]
	/// Vallum's own working folders inside a container during a restore
	static let workingPrefix = ".vallum-"

	// MARK: Clearing

	public static func clearCaches(in container: URL) throws {
		for folder in ["Library/Caches", "tmp"] {
			try _emptyFolder(container.appendingPathComponent(folder))
		}
	}

	public static func clearAllData(in container: URL) throws {
		for folder in ["Documents", "Library", "tmp"] {
			try _emptyFolder(container.appendingPathComponent(folder))
		}
	}

	/// Removes everything inside a folder but keeps the folder. Links are removed as links,
	/// so whatever they point to is never touched, and a folder that is itself a link is skipped.
	static func _emptyFolder(_ folder: URL) throws {
		let fileManager = FileManager.default
		guard (try? fileManager.attributesOfItem(atPath: folder.path))?[.type] as? FileAttributeType == .typeDirectory else {
			return
		}
		for name in try fileManager.contentsOfDirectory(atPath: folder.path) {
			let item = folder.appendingPathComponent(name)
			do {
				try fileManager.removeItem(at: item)
			} catch {
				throw AppDataActionError.failed(path: item.path, reason: error.localizedDescription)
			}
		}
	}

	// MARK: Backup

	public static func backup(_ sources: [BackupSource], bundleID: String, to directory: URL, date: Date) throws -> URL {
		let fileManager = FileManager.default
		let folder = directory.appendingPathComponent(bundleID, isDirectory: true)
		try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
		let url = _freeName(in: folder, base: _dateName(date))

		let archive = try Archive(url: url, accessMode: .create)
		do {
			for source in sources {
				try _add(source, to: archive)
			}
		} catch {
			try? fileManager.removeItem(at: url)
			throw error
		}
		return url
	}

	static func _dateName(_ date: Date) -> String {
		let formatter = DateFormatter()
		formatter.locale = Locale(identifier: "en_US_POSIX")
		formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
		return formatter.string(from: date)
	}

	/// "<base>.zip", or "<base> 2.zip" and so on when that exists, so a backup is never overwritten
	static func _freeName(in folder: URL, base: String) -> URL {
		var url = folder.appendingPathComponent(base + ".zip")
		var number = 2
		while FileManager.default.fileExists(atPath: url.path) {
			url = folder.appendingPathComponent("\(base) \(number).zip")
			number += 1
		}
		return url
	}

	/// Adds a folder's files and folders under its archive name. Links are left out, and a
	/// file that disappears or can't be read while the app runs is skipped.
	static func _add(_ source: BackupSource, to archive: Archive) throws {
		guard let enumerator = FileManager.default.enumerator(atPath: source.url.path) else { return }
		while let relative = enumerator.nextObject() as? String {
			if relative.split(separator: "/").first.map({ $0.hasPrefix(workingPrefix) }) == true {
				enumerator.skipDescendants()
				continue
			}
			let entryPath = source.archiveName + "/" + relative
			switch enumerator.fileAttributes?[.type] as? FileAttributeType {
			case .typeDirectory?:
				try archive.addEntry(with: entryPath + "/", type: .directory, uncompressedSize: Int64(0), provider: { _, _ in Data() })
			case .typeRegular?:
				let fileURL = source.url.appendingPathComponent(relative)
				guard
					let handle = try? FileHandle(forReadingFrom: fileURL),
					let size = (enumerator.fileAttributes?[.size] as? NSNumber)?.int64Value
				else {
					continue
				}
				defer { try? handle.close() }
				try archive.addEntry(with: entryPath, type: .file, uncompressedSize: size, compressionMethod: .deflate, provider: { position, chunk in
					try handle.seek(toOffset: UInt64(position))
					return handle.readData(ofLength: chunk)
				})
			default:
				// Links and anything else are not backed up
				continue
			}
		}
	}

	// MARK: Restore

	/// Replaces the backed-up items in each folder with the backup's. A safety backup of the
	/// current data is written first and its URL returned. If any step fails, the folders are
	/// put back as they were.
	public static func restore(_ backup: URL, into sources: [BackupSource], safetyDirectory: URL, date: Date) throws -> URL {
		let archive = try Archive(url: backup, accessMode: .read)
		let plan = try _plan(archive, sources: sources)

		// Named after the backup's own folder, which is the bundle ID
		let bundleID = backup.deletingLastPathComponent().lastPathComponent
		let safety = try Self.backup(sources, bundleID: bundleID, to: safetyDirectory, date: date)

		let involved = sources.filter { source in plan.contains { $0.source == source } }
		let fileManager = FileManager.default
		let token = UUID().uuidString
		var staging: [URL: URL] = [:]
		var asides: [URL: URL] = [:]
		var swapped: [(original: URL, aside: URL?)] = []

		func cleanUp() {
			for folder in staging.values { try? fileManager.removeItem(at: folder) }
			for folder in asides.values { try? fileManager.removeItem(at: folder) }
		}

		do {
			// 1. Extract everything into a staging folder inside each source
			for source in involved {
				let folder = source.url.appendingPathComponent(workingPrefix + "restore-" + token, isDirectory: true)
				try fileManager.createDirectory(at: folder, withIntermediateDirectories: false)
				staging[source.url] = folder
			}
			for item in plan {
				guard let folder = staging[item.source.url] else { continue }
				let destination = folder.appendingPathComponent(item.relative)
				if item.entry.type == .directory {
					try fileManager.createDirectory(at: destination, withIntermediateDirectories: true)
				} else {
					try fileManager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
					_ = try archive.extract(item.entry, to: destination)
				}
			}

			// 2. Swap each staged top-level item in, keeping the original aside
			for source in involved {
				guard let folder = staging[source.url] else { continue }
				let aside = source.url.appendingPathComponent(workingPrefix + "before-" + token, isDirectory: true)
				try fileManager.createDirectory(at: aside, withIntermediateDirectories: false)
				asides[source.url] = aside
				for name in try fileManager.contentsOfDirectory(atPath: folder.path) where !protectedNames.contains(name) {
					let original = source.url.appendingPathComponent(name)
					var keptAside: URL?
					if (try? fileManager.attributesOfItem(atPath: original.path)) != nil {
						let target = aside.appendingPathComponent(name)
						try fileManager.moveItem(at: original, to: target)
						keptAside = target
					}
					swapped.append((original, keptAside))
					try fileManager.moveItem(at: folder.appendingPathComponent(name), to: original)
				}
			}
		} catch {
			// Undo the swaps in reverse order
			for item in swapped.reversed() {
				try? fileManager.removeItem(at: item.original)
				if let aside = item.aside {
					try? fileManager.moveItem(at: aside, to: item.original)
				}
			}
			cleanUp()
			throw error
		}
		cleanUp()
		return safety
	}

	/// Every entry with the source it restores into. Throws before anything is written when an
	/// entry does not belong to a source or would land outside it.
	static func _plan(_ archive: Archive, sources: [BackupSource]) throws -> [(entry: Entry, source: BackupSource, relative: String)] {
		var plan: [(entry: Entry, source: BackupSource, relative: String)] = []
		for entry in archive {
			let path = entry.path
			guard let source = sources.first(where: { path.hasPrefix($0.archiveName + "/") }) else {
				throw AppDataActionError.unsafeEntry(path)
			}
			let relative = String(path.dropFirst(source.archiveName.count + 1))
			let parts = relative.split(separator: "/")
			guard !relative.hasPrefix("/"), !parts.contains(".."), !parts.contains(".") else {
				throw AppDataActionError.unsafeEntry(path)
			}
			if parts.isEmpty || entry.type == .symlink {
				continue
			}
			plan.append((entry, source, parts.joined(separator: "/")))
		}
		return plan
	}
}
