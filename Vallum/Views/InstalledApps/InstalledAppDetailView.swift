//
//  InstalledAppDetailView.swift
//  Vallum
//

import SwiftUI
import NimbleViews
import InstalledAppsCore

struct InstalledAppDetailView: View {
	let app: InstalledApp
	
	@ObservedObject private var _model = InstalledAppsViewModel.shared
	@Environment(\.dismiss) private var _dismiss
	@State private var _icon: UIImage?
	/// Related App Group folders the user chose to include in sizes, backups and clearing
	@State private var _includedGroups: Set<URL> = []
	
	var body: some View {
		NBList(app.name ?? app.bundleID) {
			Section {
				HStack(spacing: 12) {
					Group {
						if let icon = _icon {
							Image(uiImage: icon).appIconStyle(size: 64)
						} else {
							Image("App_Unknown").appIconStyle(size: 64)
						}
					}
					VStack(alignment: .leading, spacing: 2) {
						Text(app.name ?? app.bundleID)
							.font(.headline)
						Text(app.bundleID)
							.font(.subheadline)
							.foregroundStyle(.secondary)
							.textSelection(.enabled)
					}
				}
				.padding(.vertical, 4)
			}
			
			NBSection(.localized("Data")) {
				if let folder = app.dataContainer {
					LabeledContent(.localized("Size")) {
						HStack {
							if let size = _model.sizes[app.bundleID] {
								Text(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
							} else {
								ProgressView()
							}
							Button {
								Task { await _model.loadSize(for: app, force: true) }
							} label: {
								Image(systemName: "arrow.clockwise")
							}
							.buttonStyle(.borderless)
						}
					}
					Text(folder.path)
						.font(.footnote.monospaced())
						.foregroundStyle(.secondary)
						.textSelection(.enabled)
				}
			}
			
			if !app.relatedGroups.isEmpty {
				NBSection(.localized("Possibly Related App Groups")) {
					ForEach(app.relatedGroups, id: \.self) { group in
						Toggle(isOn: Binding(
							get: { _includedGroups.contains(group) },
							set: { include in
								if include {
									_includedGroups.insert(group)
								} else {
									_includedGroups.remove(group)
								}
							}
						)) {
							Text(group.lastPathComponent)
								.font(.footnote.monospaced())
						}
					}
				} footer: {
					Text(.localized("These look like they belong to this app, but Vallum can't be sure. Turn one on to include it when backing up or clearing data."))
				}
			}
			
			NBSection(.localized("Actions")) {
				Button {
					UIApplication.openApp(with: app.bundleID)
				} label: {
					Label(.localized("Open"), systemImage: "arrow.up.forward.app")
				}
				Button {} label: {
					Label(.localized("Uninstall"), systemImage: "trash")
				}
				.disabled(true)
			} footer: {
				Text(.localized("Uninstalling needs a pairing connection, which a later update adds."))
			}
		}
		.toolbar {
			ToolbarItem(placement: .confirmationAction) {
				Button(.localized("Done")) {
					_dismiss()
				}
			}
		}
		.task {
			_icon = await AppIconProvider.icon(for: app.bundleID)
			await _model.loadSize(for: app)
		}
	}
}
