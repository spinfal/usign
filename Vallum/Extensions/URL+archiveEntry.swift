//
//  URL+archiveEntry.swift
//  Vallum
//
//  Keeps archive entries inside the folder they are extracted into.
//  An entry named "../../x", or one written through a symlink planted by an
//  earlier entry, would otherwise land elsewhere in the app's storage.
//

import Foundation

struct UnsafeArchiveEntryError: LocalizedError {
	let entryPath: String

	var errorDescription: String? {
		.localized("The archive contains a file that points outside its folder (\(entryPath)), so it was not extracted.")
	}
}

extension URL {
	/// The place to write an archive entry inside this folder.
	/// Throws when the entry would end up outside it.
	func archiveDestination(for entryPath: String) throws -> URL {
		let fileManager = FileManager.default
		let base = self.standardizedFileURL.resolvingSymlinksInPath()
		let candidate = base.appendingPathComponent(entryPath).standardizedFileURL

		guard Self._isPath(candidate.path, inside: base.path) else {
			throw UnsafeArchiveEntryError(entryPath: entryPath)
		}

		// Never write through a symlink that already sits at the destination
		if Self._isSymlink(candidate, fileManager) {
			throw UnsafeArchiveEntryError(entryPath: entryPath)
		}

		// Missing folders get created under the nearest existing ancestor,
		// so that ancestor must resolve inside the folder, symlinks included
		var ancestor = candidate.deletingLastPathComponent()
		while ancestor.path.count > base.path.count, !Self._exists(ancestor, fileManager) {
			ancestor = ancestor.deletingLastPathComponent()
		}
		guard Self._isPath(ancestor.resolvingSymlinksInPath().path, inside: base.path) else {
			throw UnsafeArchiveEntryError(entryPath: entryPath)
		}

		return candidate
	}

	/// Throws when a symlink entry written at destination would point outside this folder.
	/// Signing later reads and rewrites files through such links, so they must stay inside.
	func checkArchiveSymlink(at destination: URL, target: String) throws {
		let base = self.standardizedFileURL.resolvingSymlinksInPath()
		let linked = target.hasPrefix("/")
			? URL(fileURLWithPath: target)
			: destination.deletingLastPathComponent().appendingPathComponent(target)
		guard Self._isPath(linked.standardizedFileURL.path, inside: base.path) else {
			throw UnsafeArchiveEntryError(entryPath: destination.lastPathComponent)
		}
	}
	
	private static func _isPath(_ path: String, inside basePath: String) -> Bool {
		let folder = basePath.hasSuffix("/") ? basePath : basePath + "/"
		return path == basePath || path.hasPrefix(folder)
	}

	/// True for anything at the path, including a symlink whose target is missing
	private static func _exists(_ url: URL, _ fileManager: FileManager) -> Bool {
		(try? fileManager.attributesOfItem(atPath: url.path)) != nil
	}

	/// attributesOfItem does not follow a symlink at the final path component
	private static func _isSymlink(_ url: URL, _ fileManager: FileManager) -> Bool {
		guard let attributes = try? fileManager.attributesOfItem(atPath: url.path) else { return false }
		return attributes[.type] as? FileAttributeType == .typeSymbolicLink
	}
}
