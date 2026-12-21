//
//  DirectorySizer.swift
//  Vallum
//

import Foundation

public enum DirectorySizer {
	/// The space a folder's files take on disk. Symbolic links are never followed, entries
	/// that can't be read are skipped, and it throws CancellationError once isCancelled says so.
	public static func allocatedSize(of url: URL, isCancelled: () -> Bool) throws -> Int64 {
		let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .isSymbolicLinkKey, .isRegularFileKey]
		guard let enumerator = FileManager.default.enumerator(
			at: url,
			includingPropertiesForKeys: keys,
			options: [],
			errorHandler: { _, _ in true }
		) else {
			return 0
		}
		
		var total: Int64 = 0
		for case let item as URL in enumerator {
			if isCancelled() {
				throw CancellationError()
			}
			guard
				let values = try? item.resourceValues(forKeys: Set(keys)),
				values.isSymbolicLink != true,
				values.isRegularFile == true
			else {
				continue
			}
			total += Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
		}
		return total
	}
}
