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
			// Loads iOS's app database, which also identifies folders whose own metadata can't be read
			if hasNames {
				wq_load_display_names()
			}
			let data = Self._containers(in: dataRoot, label: "data", lookUp: hasNames ? { wq_bundle_id_for_container($0) } : nil)
			let groups = hasGroups ? Self._containers(in: groupRoot, label: "group", lookUp: hasNames ? { wq_group_id_for_container($0) } : nil) : []
			let names = hasNames ? AppNameDatabase.names(for: data.map(\.identifier)) : [:]
			var apps = buildInstalledApps(dataContainers: data, groupContainers: groups, names: names)
			if hasNames {
				Self._markOffloaded(&apps)
			}
			return apps
		}.value
		// Sizes are measured again for the new list, so a refresh never shows old numbers
		sizes = [:]
		_sizeDates = [:]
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

	/// Apps whose bundle the app database doesn't know have only their data left. Skipped when
	/// the database knows hardly any bundles, since then it can't tell the two apart.
	nonisolated private static func _markOffloaded(_ apps: inout [InstalledApp]) {
		let known = apps.map { wq_bundle_path_for_id($0.bundleID) != nil }
		guard known.filter({ $0 }).count * 2 >= apps.count else { return }
		for index in apps.indices where !known[index] {
			apps[index].isOffloaded = true
		}
	}

	/// Each folder's identity from its metadata file, or else from iOS's app database
	nonisolated private static func _containers(in root: String, label: String, lookUp: ((String) -> String?)?) -> [ContainerMetadata] {
		let rootURL = URL(fileURLWithPath: root, isDirectory: true)
		let folders = (try? FileManager.default.contentsOfDirectory(atPath: root)) ?? []
		var containers: [ContainerMetadata] = []
		var fromMetadata = 0
		var fromDatabase = 0
		for folder in folders {
			let url = rootURL.appendingPathComponent(folder, isDirectory: true)
			if let metadata = ContainerMetadata(containerURL: url) {
				containers.append(metadata)
				fromMetadata += 1
			} else if let identifier = lookUp?(url.path), !identifier.isEmpty {
				containers.append(ContainerMetadata(identifier: identifier, containerURL: url))
				fromDatabase += 1
			}
		}
		print("[Installed Apps] \(label) folders: \(folders.count), named by metadata: \(fromMetadata), by app database: \(fromDatabase), unknown: \(folders.count - fromMetadata - fromDatabase)")
		return containers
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
