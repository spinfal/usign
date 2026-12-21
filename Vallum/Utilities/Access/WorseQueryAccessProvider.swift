//
//  WorseQueryAccessProvider.swift
//  Vallum
//
//  Access through worse_query by forcequit (forcequitOS), for iOS 26.0 to 26.7.3 and
//  27.0 to 27.3 beta 1. It needs an App Group in Vallum's signature.
//

import Foundation
import InstalledAppsCore

final class WorseQueryAccessProvider: FileAccessProvider {
	let method: AccessMethod = .worseQuery

	private static let _dataRoot = "/private/var/mobile/Containers/Data/Application"
	private static let _grantRoots = [
		"/private/var/mobile/Containers/Data/Application",
		"/private/var/mobile/Containers/Shared/AppGroup",
		"/private/var/mobile/Containers/Data/InternalDaemon",
		"/private/var/mobile/Containers/Data/PluginKitPlugin",
	]

	private let _queue = DispatchQueue(label: "rip.spin.vallum.worsequery")
	// Only touched on _queue
	private var _handles: [String: Int64] = [:]

	/// Why worse_query can't run here, or nil when it can. Never calls worse_query itself.
	static func unavailableReason() -> String? {
		let version = ProcessInfo.processInfo.operatingSystemVersion
		guard version.majorVersion == 26 || version.majorVersion == 27 else {
			return .localized("Not available on this iOS version.")
		}
		let groups = _appGroups()
		let eligibleVersion = WorseQueryGate.isEligible(
			majorVersion: version.majorVersion,
			minorVersion: version.minorVersion,
			patchVersion: version.patchVersion,
			build: _osBuild(),
			appGroups: ["any"]
		)
		guard eligibleVersion else {
			return .localized("Not available on this iOS version. Apple fixed it in iOS 27.3.")
		}
		guard _usableGroup(from: groups) != nil else {
			return .localized("Needs an App Group in Vallum's signature.")
		}
		return nil
	}

	func prepare() async -> AccessState {
		if let reason = Self.unavailableReason() {
			return .unavailable(reason: reason)
		}
		let granted = await _run { self._grantOnQueue(Self._dataRoot) }
		return granted
			? .working
			: .failed(reason: .localized("worse_query did not get access."))
	}

	func ensureAccess(to path: String) async -> Bool {
		guard Self.unavailableReason() == nil else { return false }
		let target = path.hasPrefix("/var/") ? "/private" + path : path
		return await _run {
			if self._handles.keys.contains(where: { target == $0 || target.hasPrefix($0 + "/") }) {
				return true
			}
			guard let root = Self._grantRoots.first(where: { target == $0 || target.hasPrefix($0 + "/") }) else {
				return false
			}
			return self._grantOnQueue(root)
		}
	}

	func shutDown() {
		_queue.async {
			for handle in self._handles.values {
				worse_query_release(handle)
			}
			self._handles.removeAll()
		}
	}

	// MARK: On the queue

	private func _grantOnQueue(_ root: String) -> Bool {
		if _handles[root] != nil { return true }
		guard let group = Self._usableGroup(from: Self._appGroups()) else { return false }
		// iOS 26 needs a different flag set, as upstream does
		let alternateFlags = ProcessInfo.processInfo.operatingSystemVersion.majorVersion == 26
		let handle = worse_query(root, group, alternateFlags, false)
		guard handle >= 0 else { return false }
		_handles[root] = handle
		return true
	}

	private func _run<T>(_ work: @escaping () -> T) async -> T {
		await withCheckedContinuation { continuation in
			_queue.async {
				continuation.resume(returning: work())
			}
		}
	}

	// MARK: Helpers

	/// The first App Group in Vallum's signature that iOS gives a folder for
	private static func _usableGroup(from groups: [String]) -> String? {
		groups.first { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) != nil }
	}

	/// The App Groups in Vallum's own entitlements, read through SecTask at runtime
	private static func _appGroups() -> [String] {
		typealias CreateFromSelf = @convention(c) (CFAllocator?) -> Unmanaged<AnyObject>?
		typealias CopyValue = @convention(c) (AnyObject, CFString, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> Unmanaged<AnyObject>?
		guard
			let security = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_NOW),
			let createSymbol = dlsym(security, "SecTaskCreateFromSelf"),
			let copySymbol = dlsym(security, "SecTaskCopyValueForEntitlement")
		else {
			return []
		}
		let create = unsafeBitCast(createSymbol, to: CreateFromSelf.self)
		let copy = unsafeBitCast(copySymbol, to: CopyValue.self)
		guard let task = create(nil)?.takeRetainedValue() else { return [] }
		let value = copy(task, "com.apple.security.application-groups" as CFString, nil)?.takeRetainedValue()
		return value as? [String] ?? []
	}

	private static func _osBuild() -> String {
		var size = 0
		sysctlbyname("kern.osversion", nil, &size, nil, 0)
		var value = [CChar](repeating: 0, count: max(size, 1))
		sysctlbyname("kern.osversion", &value, &size, nil, 0)
		return String(cString: value)
	}
}
