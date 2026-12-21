//
//  AppNameDatabase.swift
//  Vallum
//

import Foundation

/// App names from iOS's LaunchServices database, read through the access the
/// Installed Apps tab holds, plus WQ Files' built-in names for Apple apps
enum AppNameDatabase {
	/// Reads the database the first time, so call it off the main thread
	static func names(for bundleIDs: [String]) -> [String: String] {
		wq_load_display_names()
		var names: [String: String] = [:]
		for bundleID in bundleIDs {
			if let name = wq_display_name(bundleID), !name.isEmpty {
				names[bundleID] = name
			}
		}
		return names
	}
}
