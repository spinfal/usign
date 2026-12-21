//
//  TokenAccessProvider.swift
//  Vallum
//

import Foundation
import InstalledAppsCore

/// Access through tokens pasted from a helper such as blobswap.
/// Each token is consumed once per launch and the handle kept until shutDown.
final class TokenAccessProvider: FileAccessProvider {
	let method: AccessMethod = .tokens
	let store: TokenStore
	
	private var _handles: [String: Int64] = [:]
	private var _attempted: Set<String> = []
	
	init(store: TokenStore) {
		self.store = store
	}
	
	func prepare() async -> AccessState {
		// Only tokens not tried yet this launch, so new pastes work without re-consuming the rest
		for token in store.tokens where !_attempted.contains(token.raw) {
			_attempted.insert(token.raw)
			let result = SandboxExtension.consume(token.raw)
			store.record(consumeResult: result, for: token)
			if result >= 0 {
				_handles[token.raw] = result
			}
		}
		
		if store.tokens.isEmpty {
			return .unavailable(reason: .localized("No tokens pasted yet."))
		}
		if store.tokens.contains(where: { store.status(for: $0) == .working }) {
			return .working
		}
		return .failed(reason: .localized("None of the pasted tokens worked. Make new ones in blobswap and paste them again."))
	}
	
	func ensureAccess(to path: String) async -> Bool {
		guard let token = store.token(covering: path) else { return false }
		return store.status(for: token) == .working
	}
	
	func shutDown() {
		for handle in _handles.values {
			SandboxExtension.release(handle)
		}
		_handles.removeAll()
		_attempted.removeAll()
	}
}
