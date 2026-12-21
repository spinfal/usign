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
	case unsafeName(String)
	case groupNotIncluded(String)
	case rollbackIncomplete(folder: String, items: [String])
	case failed(path: String, reason: String)

	public var errorDescription: String? {
		switch self {
		case .unsafeEntry(let path):
			return "The backup contains a path that points outside the app's folders: \(path)"
		case .unsafeName(let name):
			return "\(name) can't be used as a backup folder name."
		case .groupNotIncluded(let name):
			let group = name.hasPrefix("Groups/") ? String(name.dropFirst("Groups/".count)) : name
			return "This backup also has data for \(group). Turn it on under Possibly Related App Groups, then restore again."
		case .rollbackIncomplete(let folder, let items):
			return "The restore failed and these items could not be put back: \(items.joined(separator: ", ")). The originals are kept in \(folder)."
		case .failed(let path, let reason):
			return "\(path): \(reason)"
		}
	}
}

public enum AppDataActions {
	/// Never cleared, backed up over or restored: iOS's own files in a container
	static let protectedNames: Set<String> = [".com.apple.mobile_container_manager.metadata.plist", "SystemData"]

	// MARK: Clearing

	public static func clearCaches(in container: URL) throws {
		for folder in ["Library/Caches", "tmp"] {
			try _emptyFolder(in: container, folder)
		}
	}

	public static func clearAllData(in container: URL) throws {
		for folder in ["Documents", "Library", "tmp"] {
			try _emptyFolder(in: container, folder)
		}
	}

	/// Removes everything inside a folder but keeps the folder. The folder is opened one level
	/// at a time without following links, so a folder reached through a link is skipped.
	static func _emptyFolder(in container: URL, _ relative: String) throws {
		guard let folder = SafeFolder.open(container, relative) else { return }
		defer { close(folder) }
		try SafeFolder.removeContents(of: folder)
	}

	// MARK: Backup

	public static func backup(_ sources: [BackupSource], bundleID: String, to directory: URL, date: Date) throws -> URL {
		guard _isSafeName(bundleID) else {
			throw AppDataActionError.unsafeName(bundleID)
		}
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

	/// Letters, digits, dots, dashes and underscores, and never "." or "..", so it stays one folder name
	static func _isSafeName(_ name: String) -> Bool {
		guard !name.isEmpty, name != ".", name != ".." else { return false }
		return name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-" || $0 == "_") }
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
		guard let root = SafeFolder.open(source.url, "") else { return }
		defer { close(root) }
		try SafeFolder.walk(root) { relative, file, size in
			let entryPath = source.archiveName + "/" + relative
			guard let file else {
				try archive.addEntry(with: entryPath + "/", type: .directory, uncompressedSize: Int64(0), provider: { _, _ in Data() })
				return
			}
			try archive.addEntry(with: entryPath, type: .file, uncompressedSize: size, compressionMethod: .deflate, provider: { position, chunk in
				try file.seek(toOffset: UInt64(position))
				// readData(ofLength:) raises an exception Swift can't catch when a read fails.
				// A failed or short read ends the entry early, like a file that shrank.
				return (try? file.read(upToCount: chunk)) ?? Data()
			})
		}
	}

	// MARK: Restore

	/// The App Groups a backup has data for, as their archive names ("Groups/<id>")
	public static func groupNames(in backup: URL) throws -> Set<String> {
		let archive = try Archive(url: backup, accessMode: .read)
		var names = Set<String>()
		for entry in archive {
			let parts = entry.path.split(separator: "/")
			if parts.count >= 2, parts[0] == "Groups" {
				names.insert("Groups/" + parts[1])
			}
		}
		return names
	}

	/// Replaces the backed-up items in each folder with the backup's. A safety backup of the
	/// current data is written first and its URL returned. If any step fails, the folders are
	/// put back as they were.
	public static func restore(_ backup: URL, into sources: [BackupSource], safetyDirectory: URL, date: Date) throws -> URL {
		let archive = try Archive(url: backup, accessMode: .read)
		let plan = try _plan(archive, sources: sources)

		// Named after the backup's own folder, which is the bundle ID
		let folderName = backup.deletingLastPathComponent().lastPathComponent
		let bundleID = _isSafeName(folderName) ? folderName : "Restore"
		let safety = try Self.backup(sources, bundleID: bundleID, to: safetyDirectory, date: date)

		let involved = sources.filter { source in plan.contains { $0.source == source } }
		let fileManager = FileManager.default
		// Staging and set-aside originals live in Vallum's own temporary folder, which the app
		// being restored can't reach, so it can't redirect these writes with planted links
		let work = fileManager.temporaryDirectory.appendingPathComponent("vallum-restore-" + UUID().uuidString, isDirectory: true)
		var staging: [URL: URL] = [:]
		var asides: [URL: URL] = [:]
		var swapped: [(original: URL, aside: URL?)] = []
		var stranded: [String] = []

		func cleanUp() {
			try? fileManager.removeItem(at: work)
		}

		do {
			// 1. Extract everything into a staging folder for each source
			for (index, source) in involved.enumerated() {
				let folder = work.appendingPathComponent("\(index)/staged", isDirectory: true)
				try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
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
			for (index, source) in involved.enumerated() {
				guard let folder = staging[source.url] else { continue }
				let aside = work.appendingPathComponent("\(index)/before", isDirectory: true)
				try fileManager.createDirectory(at: aside, withIntermediateDirectories: true)
				asides[source.url] = aside
				for name in try fileManager.contentsOfDirectory(atPath: folder.path) where !protectedNames.contains(name) {
					let original = source.url.appendingPathComponent(name)
					var keptAside: URL?
					if (try? fileManager.attributesOfItem(atPath: original.path)) != nil {
						let target = aside.appendingPathComponent(name)
						try fileManager.moveItem(at: original, to: target)
						keptAside = target
					}
					do {
						try fileManager.moveItem(at: folder.appendingPathComponent(name), to: original)
					} catch {
						// Nothing of the backup's is at original, so only the set-aside item goes back
						if let keptAside, (try? fileManager.moveItem(at: keptAside, to: original)) == nil {
							stranded.append(name)
						}
						throw error
					}
					// Recorded only once the backup's item is really in place
					swapped.append((original, keptAside))
				}
			}
		} catch {
			// Undo the swaps in reverse order, noting anything that could not be put back
			for item in swapped.reversed() {
				do {
					try fileManager.removeItem(at: item.original)
					if let aside = item.aside {
						try fileManager.moveItem(at: aside, to: item.original)
					}
				} catch {
					stranded.append(item.original.lastPathComponent)
				}
			}
			// Keep the set-aside originals when any could not go back, so nothing is lost
			guard stranded.isEmpty else {
				throw AppDataActionError.rollbackIncomplete(folder: work.path, items: stranded)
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
				let parts = path.split(separator: "/")
				if parts.count >= 2, parts[0] == "Groups", parts[1] != "..", parts[1] != "." {
					throw AppDataActionError.groupNotIncluded("Groups/" + parts[1])
				}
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
