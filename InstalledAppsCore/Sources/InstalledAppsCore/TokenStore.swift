//
//  TokenStore.swift
//  Vallum
//

import Foundation

public enum TokenStatus: Equatable {
	case untested
	case working
	case failed(code: Int64)
}

/// Pasted sandbox tokens, saved in settings. Whether each one works is only
/// known for the current launch, so statuses are kept in memory.
public final class TokenStore {
	private let _defaults: UserDefaults
	private let _key: String
	private var _statuses: [String: TokenStatus] = [:]

	public private(set) var tokens: [SandboxToken]

	public init(defaults: UserDefaults, key: String = "Vallum.installedApps.tokens") {
		self._defaults = defaults
		self._key = key
		let saved = defaults.stringArray(forKey: key) ?? []
		self.tokens = saved.compactMap(SandboxToken.init(raw:))
	}

	/// Adds every valid token in the pasted text, one per line, and returns the new ones
	@discardableResult
	public func add(pasted text: String) -> [SandboxToken] {
		var added: [SandboxToken] = []
		for line in text.split(whereSeparator: \.isNewline) {
			guard let token = SandboxToken(raw: String(line)), !tokens.contains(token) else { continue }
			tokens.append(token)
			added.append(token)
		}
		if !added.isEmpty {
			_save()
		}
		return added
	}

	public func remove(_ token: SandboxToken) {
		tokens.removeAll { $0 == token }
		_statuses[token.raw] = nil
		_save()
	}

	/// A token covering the path, preferring one that is known to work
	public func token(covering path: String) -> SandboxToken? {
		let covering = tokens.filter { $0.covers(path) }
		return covering.first { status(for: $0) == .working } ?? covering.first
	}

	public func status(for token: SandboxToken) -> TokenStatus {
		_statuses[token.raw] ?? .untested
	}

	/// sandbox_extension_consume returns a handle of 0 or more on success
	public func record(consumeResult: Int64, for token: SandboxToken) {
		_statuses[token.raw] = consumeResult >= 0 ? .working : .failed(code: consumeResult)
	}

	private func _save() {
		_defaults.set(tokens.map(\.raw), forKey: _key)
	}
}
