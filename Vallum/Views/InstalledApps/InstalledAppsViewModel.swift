//
//  InstalledAppsViewModel.swift
//  Vallum
//

import Foundation
import InstalledAppsCore

@MainActor
final class InstalledAppsViewModel: ObservableObject {
	static let shared = InstalledAppsViewModel()
	
	static let dataRoot = "/private/var/mobile/Containers/Data/Application"
	static let groupRoot = "/private/var/mobile/Containers/Shared/AppGroup"
	static let daemonRoot = "/private/var/mobile/Containers/Data/InternalDaemon"
	
	@Published private(set) var apps: [InstalledApp] = []
	@Published private(set) var sizes: [String: Int64] = [:]
	@Published private(set) var isLoading = false
	@Published private(set) var hasLoaded = false
	@Published private(set) var loadError: String?
	
	/// Each size was measured with the data folder at this modification date
	private var _sizeDates: [String: Date] = [:]
	
	func reload() async {
		guard !isLoading else { return }
		isLoading = true
		defer {
			isLoading = false
			hasLoaded = true
		}
		
		let access = FileAccessCoordinator.shared
		await access.start()
		guard await access.ensureAccess(to: Self.dataRoot) else {
			apps = []
			loadError = .localized("No data access method works right now. Check Settings > Installed Apps.")
			return
		}
		let hasGroups = await access.ensureAccess(to: Self.groupRoot)
		let hasNames = await access.ensureAccess(to: Self.daemonRoot)
		
		let dataRoot = Self.dataRoot
		let groupRoot = Self.groupRoot
		apps = await Task.detached(priority: .userInitiated) {
			let data = Self._containers(in: dataRoot)
			let groups = hasGroups ? Self._containers(in: groupRoot) : []
			let names = hasNames ? AppNameDatabase.names(for: data.map(\.identifier)) : [:]
			return buildInstalledApps(dataContainers: data, groupContainers: groups, names: names)
		}.value
		loadError = nil
	}
	
	func loadSize(for app: InstalledApp, force: Bool = false) async {
		guard let folder = app.dataContainer else { return }
		let modified = (try? FileManager.default.attributesOfItem(atPath: folder.path))?[.modificationDate] as? Date
		if !force, sizes[app.bundleID] != nil, _sizeDates[app.bundleID] == modified {
			return
		}
		
		let stop = _StopFlag()
		let size = await withTaskCancellationHandler {
			await Task.detached(priority: .utility) {
				try? DirectorySizer.allocatedSize(of: folder, isCancelled: { stop.isSet })
			}.value
		} onCancel: {
			stop.set()
		}
		if let size {
			sizes[app.bundleID] = size
			_sizeDates[app.bundleID] = modified
		}
	}
	
	nonisolated private static func _containers(in root: String) -> [ContainerMetadata] {
		let rootURL = URL(fileURLWithPath: root, isDirectory: true)
		let names = (try? FileManager.default.contentsOfDirectory(atPath: root)) ?? []
		return names.compactMap { ContainerMetadata(containerURL: rootURL.appendingPathComponent($0, isDirectory: true)) }
	}
}

/// Lets a row that scrolls away stop its size walk
private final class _StopFlag: @unchecked Sendable {
	private let _lock = NSLock()
	private var _value = false
	
	var isSet: Bool {
		_lock.lock()
		defer { _lock.unlock() }
		return _value
	}
	
	func set() {
		_lock.lock()
		_value = true
		_lock.unlock()
	}
}
