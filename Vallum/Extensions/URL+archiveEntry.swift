//
//  URL+archiveEntry.swift
//  Vallum
//
//  Keeps archive entries inside the folder they are extracted into.
//  An entry named "../../x" or one written through a symlink planted by an
//  earlier entry would otherwise land elsewhere in the app's storage.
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
		let base = self.standardizedFileURL.resolvingSymlinksInPath()
		let candidate = base.appendingPathComponent(entryPath).standardizedFileURL

		guard Self._isPath(candidate.path, inside: base.path) else {
			throw UnsafeArchiveEntryError(entryPath: entryPath)
		}

		// An earlier entry may have created the parent as a symlink to somewhere else
		let parent = candidate.deletingLastPathComponent()
		if FileManager.default.fileExists(atPath: parent.path) {
			guard Self._isPath(parent.resolvingSymlinksInPath().path, inside: base.path) else {
				throw UnsafeArchiveEntryError(entryPath: entryPath)
			}
		}

		return candidate
	}

	private static func _isPath(_ path: String, inside basePath: String) -> Bool {
		let folder = basePath.hasSuffix("/") ? basePath : basePath + "/"
		return path == basePath || path.hasPrefix(folder)
	}
}
