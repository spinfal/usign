//
//  InstalledApp.swift
//  Vallum
//

import Foundation

public struct InstalledApp: Identifiable, Hashable {
	public var id: String { bundleID }
	public let bundleID: String
	public var name: String?
	public var version: String?
	public var isSystem: Bool
	public var dataContainer: URL?
	/// App Group folders that look like they belong to this app. Only included in actions when the user chooses.
	public var relatedGroups: [URL]
	/// Only the data is left: the app was offloaded or removed
	public var isOffloaded: Bool = false

	public init(bundleID: String, name: String? = nil, version: String? = nil, isSystem: Bool, dataContainer: URL? = nil, relatedGroups: [URL] = []) {
		self.bundleID = bundleID
		self.name = name
		self.version = version
		self.isSystem = isSystem
		self.dataContainer = dataContainer
		self.relatedGroups = relatedGroups
	}
}

/// One entry per app data folder, with names where known. Named apps come first by name,
/// then the rest by bundle ID.
public func buildInstalledApps(dataContainers: [ContainerMetadata], groupContainers: [ContainerMetadata], names: [String: String]) -> [InstalledApp] {
	var groupURLs: [String: URL] = [:]
	for group in groupContainers where groupURLs[group.identifier] == nil {
		groupURLs[group.identifier] = group.containerURL
	}
	let groupIDs = groupContainers.map(\.identifier)

	var seen = Set<String>()
	var apps: [InstalledApp] = []
	for container in dataContainers where seen.insert(container.identifier).inserted {
		let related = relatedGroupIdentifiers(for: container.identifier, in: groupIDs).compactMap { groupURLs[$0] }
		apps.append(InstalledApp(
			bundleID: container.identifier,
			name: names[container.identifier],
			isSystem: container.identifier.hasPrefix("com.apple."),
			dataContainer: container.containerURL,
			relatedGroups: related
		))
	}

	return apps.sorted { lhs, rhs in
		switch (lhs.name, rhs.name) {
		case let (left?, right?):
			let order = left.localizedStandardCompare(right)
			return order == .orderedSame ? lhs.bundleID < rhs.bundleID : order == .orderedAscending
		case (.some, .none):
			return true
		case (.none, .some):
			return false
		case (.none, .none):
			return lhs.bundleID < rhs.bundleID
		}
	}
}

/// App Groups whose name, without "group.", is the bundle ID, sits under it, or is a prefix
/// of it with at least two parts (so "group.com" never matches every com app)
public func relatedGroupIdentifiers(for bundleID: String, in groupIDs: [String]) -> [String] {
	var seen = Set<String>()
	return groupIDs.filter { groupID in
		guard seen.insert(groupID).inserted else { return false }
		let base = groupID.hasPrefix("group.") ? String(groupID.dropFirst("group.".count)) : groupID
		guard base.split(separator: ".").count >= 2 else { return false }
		return base == bundleID || base.hasPrefix(bundleID + ".") || bundleID.hasPrefix(base + ".")
	}
}
