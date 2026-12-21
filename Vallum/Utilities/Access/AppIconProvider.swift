//
//  AppIconProvider.swift
//  Vallum
//

import UIKit

/// Icons for the Installed Apps list. iOS's own copy comes first. The App Store's is
/// used only when the user turned it on, because looking it up sends the bundle ID to Apple
@MainActor
enum AppIconProvider {
	static let appStoreLookupKey = "Vallum.installedApps.appStoreIcons"
	
	private static var _icons: [String: UIImage] = [:]
	private static var _misses: Set<String> = []
	
	static func icon(for bundleID: String) async -> UIImage? {
		if let icon = _icons[bundleID] { return icon }
		if _misses.contains(bundleID) { return nil }
		
		// UIKit's icon call waits for the main thread, so it runs here and not in the background
		if let icon = VLAppIcon.icon(forBundleID: bundleID) {
			_icons[bundleID] = icon
			return icon
		}
		if UserDefaults.standard.bool(forKey: appStoreLookupKey), let icon = await _appStoreIcon(for: bundleID) {
			_icons[bundleID] = icon
			return icon
		}
		_misses.insert(bundleID)
		return nil
	}
	
	/// Forget icons that were not found, after the App Store setting changes
	static func forgetMisses() {
		_misses.removeAll()
	}
	
	private static func _appStoreIcon(for bundleID: String) async -> UIImage? {
		var components = URLComponents(string: "https://itunes.apple.com/lookup")
		components?.queryItems = [URLQueryItem(name: "bundleId", value: bundleID)]
		guard let url = components?.url else { return nil }
		let lookup = try? await URLSession.shared.data(from: url)
		guard
			let data = lookup?.0,
			let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
			let first = (json["results"] as? [[String: Any]])?.first,
			let artwork = (first["artworkUrl100"] as? String).flatMap(URL.init(string:))
		else {
			return nil
		}
		let image = try? await URLSession.shared.data(from: artwork)
		return image.flatMap { UIImage(data: $0.0) }
	}
}
