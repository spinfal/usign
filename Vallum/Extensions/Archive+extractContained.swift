//
//  Archive+extractContained.swift
//  Vallum
//
//  Extracts a zip so nothing in it can land, or point, outside where it belongs.
//
//  Files and folders are written first, while no link from the archive exists.
//  Symlinks come after. Vallum creates each one itself at its real location, and
//  only when its target exists and stays inside the innermost .app the link sits in
//  (or inside the extraction folder when it is in no app). Paths are walked on disk
//  one component at a time and every check fails closed.
//
//  A target may climb with ".." only before it passes through another link. That
//  keeps links contained even after signing swaps a link for a real folder or an
//  app is copied somewhere else. Links that fail a check are skipped, not created,
//  so they cannot point anywhere, and the rest of the archive still extracts.
//

import Foundation
import ZIPFoundation

extension Archive {
	static let maxSymlinkEntries = 10_000

	/// Extracts every entry into folder, which should be new and empty.
	/// progress gets the fraction handled. With linkFolder set (for example "Payload"),
	/// links are only kept inside an .app within that folder.
	func extractContained(into folder: URL, linkFolder: String? = nil, progress: (Double) -> Void) throws {
		let fileManager = FileManager.default
		let entries = Array(self)
		let total = Double(Swift.max(entries.count, 1))
		var symlinks: [Entry] = []
		var writtenFiles = Set<String>()

		for (index, entry) in entries.enumerated() {
			progress(Double(index) / total)
			if entry.type == .symlink {
				symlinks.append(entry)
				continue
			}
			let destination = try folder.archiveDestination(for: Self.entryPath(entry))
			if entry.type == .directory {
				try fileManager.createDirectory(at: destination, withIntermediateDirectories: true)
			} else {
				try fileManager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
				// A name listed twice: the last copy wins, as with the Zip library.
				// Only files this run wrote itself are replaced, never links.
				if writtenFiles.contains(destination.path) {
					try fileManager.removeItem(at: destination)
				}
				_ = try extract(entry, to: destination)
				writtenFiles.insert(destination.path)
			}
		}

		guard symlinks.count <= Self.maxSymlinkEntries else {
			throw UnsafeArchiveEntryError(entryPath: "\(symlinks.count) links")
		}
		if !symlinks.isEmpty {
			try _createSymlinks(symlinks, in: folder, linkFolder: linkFolder)
		}
		progress(1.0)
	}

	/// The entry's name as the Zip library would write it: UTF-8 first (CP437 only when
	/// that fails) and backslashes as folder separators
	static func entryPath(_ entry: Entry) -> String {
		let utf8 = entry.path(using: .utf8)
		let name = utf8.isEmpty ? entry.path : utf8
		return name.replacingOccurrences(of: "\\", with: "/")
	}

	/// Creates links in passes, so a link whose target goes through another link is made
	/// once that link exists. Links that never become safe are skipped and logged.
	private func _createSymlinks(_ entries: [Entry], in folder: URL, linkFolder: String?) throws {
		let fileManager = FileManager.default
		let folderPath = folder.standardizedFileURL.resolvingSymlinksInPath().path
		var pending: [(path: String, target: String)] = []

		for entry in entries {
			let path = Self.entryPath(entry)
			var data = Data()
			_ = try extract(entry, consumer: { data.append($0) })
			guard
				let target = String(data: data, encoding: .utf8),
				!target.isEmpty,
				!target.contains("\0"),
				!target.hasPrefix("/"),
				!path.split(separator: "/").contains(".."),
				ContainedPath.linkRoot(for: path, linkFolder: linkFolder) != nil
			else {
				print("Skipped unsafe link in archive: \(path)")
				continue
			}
			// The parent folder may only exist as part of this link's path
			if let destination = try? folder.archiveDestination(for: path) {
				try? fileManager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
			}
			pending.append((path, target))
		}

		while !pending.isEmpty {
			var waiting: [(path: String, target: String)] = []
			for item in pending {
				let parentRelative = (item.path as NSString).deletingLastPathComponent
				let name = (item.path as NSString).lastPathComponent
				guard
					!name.isEmpty, name != ".", name != "..",
					let rootRelative = ContainedPath.linkRoot(for: item.path, linkFolder: linkFolder),
					let rootPath = ContainedPath.resolve(rootRelative, from: folderPath, root: folderPath),
					let parent = ContainedPath.resolve(parentRelative, from: folderPath, root: folderPath),
					ContainedPath.isInside(parent, rootPath),
					ContainedPath.resolve(item.target, from: parent, root: rootPath) != nil
				else {
					waiting.append(item)
					continue
				}
				let linkPath = (parent as NSString).appendingPathComponent(name)
				guard (try? fileManager.attributesOfItem(atPath: linkPath)) == nil else {
					print("Skipped link that would replace an existing item: \(item.path)")
					continue
				}
				try fileManager.createSymbolicLink(atPath: linkPath, withDestinationPath: item.target)
			}
			// No progress: the rest are dangling, escaping or depend on each other
			if waiting.count == pending.count {
				for item in waiting {
					print("Skipped link that does not resolve safely: \(item.path)")
				}
				return
			}
			pending = waiting
		}
	}
}

enum ZipSafety {
	/// True when the archive is safe to hand to the Zip library as it is. That library
	/// writes every entry where its raw name points, with no containment check of its
	/// own. So this reads the raw central directory itself, the same bytes Zip reads,
	/// rather than ZIPFoundation's decoded names. Anything unusual counts as unsafe and
	/// goes through extractContained instead.
	static func isPlainArchive(_ url: URL) -> Bool {
		guard let data = try? Data(contentsOf: url, options: .alwaysMapped) else { return false }
		return data.withUnsafeBytes { buffer in
			_isPlain(buffer.bindMemory(to: UInt8.self))
		}
	}

	private static func _isPlain(_ bytes: UnsafeBufferPointer<UInt8>) -> Bool {
		let count = bytes.count
		func u16(_ offset: Int) -> Int { Int(bytes[offset]) | Int(bytes[offset + 1]) << 8 }
		func u32(_ offset: Int) -> Int { u16(offset) | u16(offset + 2) << 16 }

		// End of central directory record: the highest signature in the same window minizip
		// searches. One that minizip would not find, or would read past the end, is not plain.
		let eocdSize = 22
		guard count >= eocdSize else { return false }
		var eocd = -1
		var position = count - 4
		let lowest = max(0, count - 0xFFFF)
		while position >= lowest {
			if bytes[position] == 0x50, bytes[position + 1] == 0x4B, bytes[position + 2] == 0x05, bytes[position + 3] == 0x06 {
				eocd = position
				break
			}
			position -= 1
		}
		guard eocd >= 0, eocd <= count - eocdSize else { return false }
		// The archive comment must run exactly to the end of the file
		guard u16(eocd + 20) == count - eocd - eocdSize else { return false }
		// A ZIP64 locator anywhere in the searched window means the two libraries may
		// read different directories
		var scan = lowest
		while scan + 4 <= count {
			if bytes[scan] == 0x50, bytes[scan + 1] == 0x4B, bytes[scan + 2] == 0x06, bytes[scan + 3] == 0x07 {
				return false
			}
			scan += 1
		}

		let entriesOnDisk = u16(eocd + 8)
		let totalEntries = u16(eocd + 10)
		let directorySize = u32(eocd + 12)
		let directoryOffset = u32(eocd + 16)
		// ZIP64 markers, multi-disk archives, or data placed before the zip: not plain
		guard
			u16(eocd + 4) == 0, u16(eocd + 6) == 0,
			entriesOnDisk == totalEntries,
			// minizip treats a directory size of 0xFFFF as a ZIP64 marker too
			totalEntries != 0xFFFF, directorySize != 0xFFFF, directorySize != 0xFFFF_FFFF, directoryOffset != 0xFFFF_FFFF,
			directoryOffset + directorySize == eocd
		else {
			return false
		}

		var offset = directoryOffset
		for _ in 0..<totalEntries {
			let headerSize = 46
			guard offset + headerSize <= eocd,
				  bytes[offset] == 0x50, bytes[offset + 1] == 0x4B, bytes[offset + 2] == 0x01, bytes[offset + 3] == 0x02
			else {
				return false
			}
			let nameLength = u16(offset + 28)
			let extraLength = u16(offset + 30)
			let commentLength = u16(offset + 32)
			let flags = u16(offset + 8)
			let externalAttributes = u32(offset + 38)
			let nameStart = offset + headerSize
			guard nameLength > 0, nameStart + nameLength <= eocd else { return false }
			// Encrypted entries are read differently by each library
			if flags & 0x0001 != 0 { return false }

			// Only plain files and folders go to the Zip library. Links and other special
			// types take the contained path, whichever system made the archive.
			let fileType = (externalAttributes >> 16) & 0o170000
			if fileType != 0, fileType != 0o100000, fileType != 0o040000 {
				return false
			}
			let name = Array(bytes[nameStart..<(nameStart + nameLength)])
			// The Zip library turns backslashes into slashes, so both count as separators
			let isSeparator: (UInt8) -> Bool = { $0 == 0x2F || $0 == 0x5C }
			guard
				let first = name.first, !isSeparator(first),
				!name.contains(0x00),
				String(bytes: name, encoding: .utf8) != nil,
				!name.split(whereSeparator: isSeparator).contains(where: { $0.elementsEqual([0x2E, 0x2E]) })
			else {
				return false
			}
			offset = nameStart + nameLength + extraLength + commentLength
		}
		// The directory must end exactly where the end record says it does
		return offset == eocd
	}
}

enum ContainedPath {
	/// Darwin's own limit on links followed while resolving one path
	static let maxLinkHops = 32

	/// The folder a link at entryPath must stay inside, relative to the extraction folder:
	/// the innermost .app above it. Outside any .app, the extraction folder itself ("").
	/// With linkFolder set, the .app must be inside linkFolder, otherwise nil.
	static func linkRoot(for entryPath: String, linkFolder: String?) -> String? {
		let components = entryPath.split(separator: "/", omittingEmptySubsequences: true).map { String($0) }
		let parents = components.dropLast()
		var root: [String]?
		for (index, component) in parents.enumerated() where component.lowercased().hasSuffix(".app") {
			root = Array(parents.prefix(index + 1))
		}
		if let linkFolder {
			let required = linkFolder.split(separator: "/").map { String($0) }
			guard let root, root.count > required.count, Array(root.prefix(required.count)) == required else {
				return nil
			}
			return root.joined(separator: "/")
		}
		return root?.joined(separator: "/") ?? ""
	}

	/// Follows relative from start one component at a time, reading links the way the
	/// kernel does, and returns the real path. Returns nil when a component is missing,
	/// a link is absolute, there are too many links, ".." comes after a followed link,
	/// or any step leaves root. start must already be a real path.
	static func resolve(_ relative: String, from start: String, root: String) -> String? {
		let fileManager = FileManager.default
		guard isInside(start, root) else { return nil }
		var current = start
		var parts = relative.split(separator: "/", omittingEmptySubsequences: true).map { String($0) }
		var hops = 0
		var index = 0

		while index < parts.count {
			let part = parts[index]
			index += 1
			if part == "." { continue }
			if part == ".." {
				// Climbing after a link depends on where that link points today,
				// which can change later, so it is never allowed
				guard hops == 0 else { return nil }
				current = (current as NSString).deletingLastPathComponent
				guard isInside(current, root) else { return nil }
				continue
			}
			let next = (current as NSString).appendingPathComponent(part)
			// attributesOfItem does not follow a link at the last component
			guard let attributes = try? fileManager.attributesOfItem(atPath: next) else { return nil }
			if attributes[.type] as? FileAttributeType == .typeSymbolicLink {
				hops += 1
				guard
					hops <= maxLinkHops,
					let target = try? fileManager.destinationOfSymbolicLink(atPath: next),
					!target.isEmpty,
					!target.hasPrefix("/")
				else {
					return nil
				}
				// The link's target replaces it, resolved from the folder the link is in
				let expanded = target.split(separator: "/", omittingEmptySubsequences: true).map { String($0) }
				parts = expanded + Array(parts[index...])
				index = 0
				continue
			}
			current = next
			guard isInside(current, root) else { return nil }
		}
		return current
	}

	static func isInside(_ path: String, _ root: String) -> Bool {
		let folder = root.hasSuffix("/") ? root : root + "/"
		return path == root || path.hasPrefix(folder)
	}
}
