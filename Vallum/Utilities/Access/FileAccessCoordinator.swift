//
//  FileAccessCoordinator.swift
//  Vallum
//

import Foundation
import CryptoKit
import InstalledAppsCore

/// Picks the first enabled access method that works and hands out access through it.
/// Nothing runs until the user turns a method on in Settings > Installed Apps.
@MainActor
final class FileAccessCoordinator: ObservableObject {
	static let shared = FileAccessCoordinator()

	@Published private(set) var states: [AccessMethod: AccessState] = [:]
	@Published private(set) var activeMethod: AccessMethod?
	@Published private(set) var isProbing = false
	@Published private(set) var tokens: [SandboxToken] = []

	let tokenStore = TokenStore(defaults: .standard)
	private let _preferences = AccessPreferences(defaults: .standard)
	private let _cache = AccessChoiceCache(defaults: .standard)
	private var _providers: [AccessMethod: FileAccessProvider] = [:]
	private var _startedThisLaunch = false
	/// The check that is running, so callers wait for it instead of reading a half-done result
	private var _probeTask: Task<Void, Never>?
	/// Settings changed while a check ran, so it runs once more when it ends
	private var _needsReprobe = false
	private static var _signature: String?

	/// The methods this build can use, in the order the setup page shows them
	let availableMethods: [AccessMethod] = [.tokens, .hotd0g, .worseQuery]

	init() {
		_providers[.tokens] = TokenAccessProvider(store: tokenStore)
		_providers[.hotd0g] = Hotd0gAccessProvider()
		_providers[.worseQuery] = WorseQueryAccessProvider()
		tokens = tokenStore.tokens
		for method in AccessMethod.allCases {
			states[method] = isEnabled(method) ? .untested : .off
		}
	}

	var hotd0g: Hotd0gAccessProvider? {
		_providers[.hotd0g] as? Hotd0gAccessProvider
	}

	var isAnyEnabled: Bool {
		availableMethods.contains { isEnabled($0) }
	}

	func isEnabled(_ method: AccessMethod) -> Bool {
		_preferences.isEnabled(method)
	}

	/// Runs once per launch, and only when the user has turned something on.
	/// Waits for a check that is already running.
	func start() async {
		if let running = _probeTask {
			await running.value
			return
		}
		guard !_startedThisLaunch, isAnyEnabled else { return }
		_startedThisLaunch = true
		await _probe()
	}

	func ensureAccess(to path: String) async -> Bool {
		await start()
		if let running = _probeTask {
			await running.value
		}
		if let active = activeMethod, let provider = _providers[active], await provider.ensureAccess(to: path) {
			return true
		}
		// Another enabled method may cover a folder the active one does not. Ones not tried yet are tried now.
		let enabled = Set(availableMethods.filter { isEnabled($0) })
		for method in orderedMethods(enabled: enabled, remembered: nil) where method != activeMethod {
			guard let provider = _providers[method] else { continue }
			if states[method] == .untested {
				states[method] = await provider.prepare()
			}
			if states[method] == .working, await provider.ensureAccess(to: path) {
				return true
			}
		}
		return false
	}

	func setEnabled(_ enabled: Bool, for method: AccessMethod) async {
		_preferences.setEnabled(enabled, for: method)
		if enabled {
			states[method] = .untested
		} else {
			_providers[method]?.shutDown()
			states[method] = .off
			if activeMethod == method {
				activeMethod = nil
			}
		}
		// Turning a method on is the user opting in, so try it now
		_startedThisLaunch = true
		await _probe()
	}

	func addTokens(_ text: String) async {
		tokenStore.add(pasted: text)
		tokens = tokenStore.tokens
		if isEnabled(.tokens) {
			await _probe()
		}
	}

	func removeToken(_ token: SandboxToken) async {
		tokenStore.remove(token)
		tokens = tokenStore.tokens
		if isEnabled(.tokens) {
			await _probe()
		}
	}

	/// Tries again after the user changed something, such as the carrier folder
	func retry() async {
		_startedThisLaunch = true
		await _probe()
	}

	// MARK: Probing

	private func _probe() async {
		if let running = _probeTask {
			// A check is already running with settings read before this change
			_needsReprobe = true
			await running.value
			return
		}
		let task = Task { await self._runProbe() }
		_probeTask = task
		await task.value
		_probeTask = nil
		if _needsReprobe {
			_needsReprobe = false
			await _probe()
		}
	}

	private func _runProbe() async {
		isProbing = true
		defer { isProbing = false }

		let build = Self._osBuild()
		let signature = await Self._appSignature()
		let enabled = Set(availableMethods.filter { isEnabled($0) })
		var found: AccessMethod?

		for method in orderedMethods(enabled: enabled, remembered: _cache.remembered(build: build, signature: signature)) {
			// Once one works the escapes are left alone, but pasted tokens are always tried,
			// since that is cheap and tells the user whether each token still works
			if found != nil && method != .tokens { continue }
			guard let provider = _providers[method] else { continue }
			let state = await provider.prepare()
			states[method] = state
			if state == .working && found == nil {
				found = method
				_cache.remember(method, build: build, signature: signature)
			}
		}
		for method in AccessMethod.allCases where !enabled.contains(method) {
			states[method] = .off
		}
		// Set once at the end, so nobody reads "no method" while the check runs
		activeMethod = found
		tokens = tokenStore.tokens
	}

	private static func _osBuild() -> String {
		var size = 0
		sysctlbyname("kern.osversion", nil, &size, nil, 0)
		var value = [CChar](repeating: 0, count: max(size, 1))
		sysctlbyname("kern.osversion", &value, &size, nil, 0)
		return String(cString: value)
	}

	/// A hash of Vallum's executable, so a re-sign or update counts as a new signature
	private static func _appSignature() async -> String {
		if let signature = _signature { return signature }
		let signature = await Task.detached(priority: .utility) { () -> String in
			guard
				let url = Bundle.main.executableURL,
				let data = try? Data(contentsOf: url, options: .alwaysMapped)
			else {
				return "unknown"
			}
			return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
		}.value
		_signature = signature
		return signature
	}
}
