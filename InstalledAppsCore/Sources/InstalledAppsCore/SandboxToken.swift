//
//  SandboxToken.swift
//  Vallum
//

import Foundation

/// A sandbox extension token, as made by a helper such as blobswap.
/// Its last field, after the final separator, is the folder it grants access to.
public struct SandboxToken: Codable, Hashable {
	public let raw: String
	public let path: String

	private static let _separator: Character = ";"

	public init?(raw: String) {
		let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
		guard
			trimmed.contains(Self._separator),
			let last = trimmed.split(separator: Self._separator, omittingEmptySubsequences: false).last
		else {
			return nil
		}
		let path = Self.normalize(String(last))
		guard path.hasPrefix("/") else { return nil }
		self.raw = trimmed
		self.path = path
	}

	/// True for the token's folder itself and anything inside it, compared on whole path components
	public func covers(_ path: String) -> Bool {
		let target = Self.normalize(path)
		if target == self.path { return true }
		let folder = self.path == "/" ? "/" : self.path + "/"
		return target.hasPrefix(folder)
	}

	/// /var is a link to /private/var on iOS, so both spellings name the same folder
	static func normalize(_ path: String) -> String {
		var result = path
		if result == "/var" || result.hasPrefix("/var/") {
			result = "/private" + result
		}
		while result.count > 1 && result.hasSuffix("/") {
			result.removeLast()
		}
		return result
	}
}
