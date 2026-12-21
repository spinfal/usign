//
//  InstalledAppRow.swift
//  Vallum
//

import SwiftUI
import NimbleViews
import InstalledAppsCore

struct InstalledAppRow: View {
	let app: InstalledApp
	let size: Int64?

	@State private var _icon: UIImage?

	var body: some View {
		HStack(spacing: 9) {
			Group {
				if let icon = _icon {
					Image(uiImage: icon).appIconStyle(size: 57)
				} else {
					Image("App_Unknown").appIconStyle(size: 57)
				}
			}

			NBTitleWithSubtitleView(
				title: app.name ?? app.bundleID,
				subtitle: _subtitle,
				linelimit: 0
			)

			Spacer()

			Image(systemName: "chevron.right")
				.foregroundColor(.secondary)
				.font(.footnote)
		}
		.contentShape(Rectangle())
		.task(id: app.bundleID) {
			_icon = await AppIconProvider.icon(for: app.bundleID)
		}
	}

	private var _subtitle: String {
		var parts: [String] = []
		if app.name != nil {
			parts.append(app.bundleID)
		}
		if let size {
			parts.append(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
		}
		if app.isOffloaded {
			parts.append(.localized("Offloaded or removed"))
		}
		return parts.joined(separator: " • ")
	}
}
