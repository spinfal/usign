//
//  Hotd0gAccessProvider.swift
//  Vallum
//
//  Access through hotd0g, a bug in the Siri Shortcuts service found by lost
//  (lostfnm), using the code from kolbicz's WQ Files in Access/WQFiles.
//

import Foundation
import InstalledAppsCore

final class Hotd0gAccessProvider: FileAccessProvider {
	let method: AccessMethod = .hotd0g

	static let dataRoot = "/private/var/mobile/Containers/Data/Application"

	/// Folders under Containers that are granted as a whole when something inside them is needed
	private static let _grantRoots = [
		"/private/var/mobile/Containers/Data/Application",
		"/private/var/mobile/Containers/Shared/AppGroup",
		"/private/var/mobile/Containers/Data/InternalDaemon",
		"/private/var/mobile/Containers/Data/PluginKitPlugin",
	]

	private let _carrierBookmarkKey: String
	private let _queue = DispatchQueue(label: "rip.spin.vallum.hotd0g")
	// Only touched on _queue
	private var _handles: [String: Int64] = [:]
	// Read from the main thread, so it has its own lock and never waits for a hotd0g call
	private let _flagLock = NSLock()
	private var _needsCarrierFolderValue = false

	init(carrierBookmarkKey: String = "Vallum.installedApps.carrierBookmark") {
		self._carrierBookmarkKey = carrierBookmarkKey
	}

	/// True when hotd0g needs a folder picked under On My iPhone before it can work
	var needsCarrierFolder: Bool {
		_flagLock.lock()
		defer { _flagLock.unlock() }
		return _needsCarrierFolderValue
	}
	
	private func _setNeedsCarrierFolder(_ value: Bool) {
		_flagLock.lock()
		_needsCarrierFolderValue = value
		_flagLock.unlock()
	}

	func prepare() async -> AccessState {
		await _run { self._prepareOnQueue() }
	}

	func ensureAccess(to path: String) async -> Bool {
		await _run { self._ensureAccessOnQueue(to: path) }
	}

	func shutDown() {
		// Queued behind any running hotd0g call, so the caller never waits for it
		_queue.async {
			for handle in self._handles.values {
				SandboxExtension.release(handle)
			}
			self._handles.removeAll()
			wq_hotdog_reset()
		}
	}

	/// Saves a folder picked under On My iPhone as hotd0g's carrier
	func setCarrierFolder(_ url: URL) async throws {
		// On the queue, since WQHotdog may hold its own locks while a grant runs
		let accepted = await _run { wq_hotdog_set_carrier_url(url) }
		guard accepted else {
			throw Hotd0gError.carrierRejected
		}
		if let bookmark = try? url.bookmarkData() {
			UserDefaults.standard.set(bookmark, forKey: _carrierBookmarkKey)
		}
		_setNeedsCarrierFolder(false)
	}

	// MARK: On the queue

	private func _prepareOnQueue() -> AccessState {
		_restoreCarrierOnQueue()
		if _handles[Self.dataRoot] != nil {
			return .working
		}

		let handle = wq_hotdog_token(Self.dataRoot)
		if handle >= 0 {
			_handles[Self.dataRoot] = handle
			_setNeedsCarrierFolder(false)
			return .working
		}

		if wq_hotdog_service_refused() {
			return .failed(reason: .localized("The Siri service hotd0g uses stopped answering. Restart your device and try again."))
		}
		// The header leaves this unannotated, so "no problem" arrives as an empty string
		if !wq_hotdog_identity_problem().isEmpty {
			return .failed(reason: .localized("The Siri service hotd0g uses does not recognise Vallum's signature. Use tokens from blobswap instead."))
		}
		if !wq_hotdog_plain_bookmark_available() && !wq_hotdog_has_carrier() {
			_setNeedsCarrierFolder(true)
			return .unavailable(reason: .localized("hotd0g needs a folder under On My iPhone. Choose one to continue."))
		}
		return .failed(reason: .localized("hotd0g did not get access (\(handle)): \(wq_hotdog_status())"))
	}

	private func _ensureAccessOnQueue(to path: String) -> Bool {
		let target = Self._normalize(path)
		if _handles.keys.contains(where: { Self._isInside(target, $0) }) {
			return true
		}
		guard
			let root = Self._grantRoots.first(where: { Self._isInside(target, $0) }),
			wq_hotdog_supports(root)
		else {
			return false
		}
		let handle = wq_hotdog_token(root)
		guard handle >= 0 else { return false }
		_handles[root] = handle
		return true
	}

	private func _restoreCarrierOnQueue() {
		guard
			!wq_hotdog_has_carrier(),
			let bookmark = UserDefaults.standard.data(forKey: _carrierBookmarkKey)
		else {
			return
		}
		var isStale = false
		if let url = try? URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &isStale) {
			_ = wq_hotdog_set_carrier_url(url)
		}
	}

	// MARK: Helpers

	private func _run<T>(_ work: @escaping () -> T) async -> T {
		await withCheckedContinuation { continuation in
			_queue.async {
				continuation.resume(returning: work())
			}
		}
	}

	private static func _normalize(_ path: String) -> String {
		path.hasPrefix("/var/") ? "/private" + path : path
	}

	private static func _isInside(_ path: String, _ folder: String) -> Bool {
		path == folder || path.hasPrefix(folder + "/")
	}
}

enum Hotd0gError: LocalizedError {
	case carrierRejected

	var errorDescription: String? {
		switch self {
		case .carrierRejected:
			return .localized("That folder can't be used. Choose a folder under On My iPhone.")
		}
	}
}
