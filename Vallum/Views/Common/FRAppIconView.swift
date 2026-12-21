//
//  FRAppIconView.swift
//  Feather
//
//  Created by samara on 18.04.2025.
//

import SwiftUI

struct FRAppIconView: View {
	private var _app: AppInfoPresentable
	private var _size: CGFloat
	
	init(app: AppInfoPresentable, size: CGFloat = 87) {
		self._app = app
		self._size = size
	}
	
	var body: some View {
		if let uiImage = AppIconCache.image(for: _app) {
			Image(uiImage: uiImage)
				.appIconStyle(size: _size)
		} else {
			Image("App_Unknown")
				.appIconStyle(size: _size)
		}
	}
}

/// Keeps decoded app icons in memory so rows do not list folders and decode PNGs on every render.
/// Entries are checked against the icon file's modification date, so an edited icon still shows.
enum AppIconCache {
	private final class _Entry {
		let image: UIImage
		let modified: Date

		init(image: UIImage, modified: Date) {
			self.image = image
			self.modified = modified
		}
	}

	private static let _images = NSCache<NSString, _Entry>()
	private static let _appFolders = NSCache<NSString, NSURL>()

	static func image(for app: AppInfoPresentable) -> UIImage? {
		guard let uuid = app.uuid else { return nil }
		let icon = app.icon ?? ""
		guard let file = _iconFile(for: app, uuid: uuid, icon: icon) else { return nil }

		let key = _imageKey(isSigned: app.isSigned, uuid: uuid, icon: icon)
		if let entry = _images.object(forKey: key), entry.modified == file.modified {
			return entry.image
		}

		// Misses are never cached, so an icon that appears later still shows
		guard let image = UIImage(contentsOfFile: file.url.path) else { return nil }
		// Decode once here instead of on every draw
		let prepared = image.preparingForDisplay() ?? image
		_images.setObject(_Entry(image: prepared, modified: file.modified), forKey: key)
		return prepared
	}

	static func remove(for app: AppInfoPresentable) {
		guard let uuid = app.uuid else { return }
		_images.removeObject(forKey: _imageKey(isSigned: app.isSigned, uuid: uuid, icon: app.icon ?? ""))
		_appFolders.removeObject(forKey: _folderKey(isSigned: app.isSigned, uuid: uuid))
	}

	private static func _iconFile(for app: AppInfoPresentable, uuid: String, icon: String) -> (url: URL, modified: Date)? {
		let folderKey = _folderKey(isSigned: app.isSigned, uuid: uuid)
		// A stat on the known .app folder is much cheaper than listing the uuid folder again
		if let folder = _appFolders.object(forKey: folderKey) {
			if let file = _resolve(icon, in: folder as URL) {
				return file
			}
			// The folder is still there, so the app simply has no icon file
			if _modificationDate(of: folder as URL) != nil {
				return nil
			}
		}

		// Not known yet, or the .app folder was renamed in Files
		guard let folder = Storage.shared.getAppDirectory(for: app) else { return nil }
		_appFolders.setObject(folder as NSURL, forKey: folderKey)
		return _resolve(icon, in: folder)
	}

	/// Finds the file UIImage(contentsOfFile:) would load for icon. Apps list icons by base
	/// name ("AppIcon60x60"), and the file on disk is usually "AppIcon60x60@2x.png".
	private static func _resolve(_ icon: String, in folder: URL) -> (url: URL, modified: Date)? {
		guard !icon.isEmpty else { return nil }
		let ns = icon as NSString
		let hasExtension = !ns.pathExtension.isEmpty
		let base = hasExtension ? ns.deletingPathExtension : icon
		let ext = hasExtension ? ns.pathExtension : "png"
		var names: [String] = hasExtension ? [] : [icon]
		for suffix in ["", "~ipad"] {
			names += ["\(base)@3x\(suffix).\(ext)", "\(base)@2x\(suffix).\(ext)", "\(base)\(suffix).\(ext)"]
		}
		// A name like "Icon.png" goes last so Icon@2x.png wins, as UIImage(contentsOfFile:) does
		if hasExtension {
			names.append(icon)
		}
		for name in names {
			let url = folder.appendingPathComponent(name)
			if let modified = _modificationDate(of: url) {
				return (url, modified)
			}
		}
		return nil
	}

	private static func _modificationDate(of url: URL) -> Date? {
		(try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
	}

	private static func _folderKey(isSigned: Bool, uuid: String) -> NSString {
		"\(isSigned)|\(uuid)" as NSString
	}

	private static func _imageKey(isSigned: Bool, uuid: String, icon: String) -> NSString {
		"\(isSigned)|\(uuid)|\(icon)" as NSString
	}
}
