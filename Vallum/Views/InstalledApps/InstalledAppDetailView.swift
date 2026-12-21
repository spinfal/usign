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
	@State private var _busyText: String?
	@State private var _isChoosingBackup = false
	@State private var _backups: [URL] = []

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

			if let folder = app.dataContainer {
				NBSection(.localized("Manage Data")) {
					NavigationLink {
						FilesView(directoryURL: folder, confirmsChanges: true)
					} label: {
						Label(.localized("Browse Data"), systemImage: "folder")
					}
					Button {
						_confirmClearCaches()
					} label: {
						Label(.localized("Clear Caches"), systemImage: "wind")
					}
					Button {
						_confirmBackUp()
					} label: {
						Label(.localized("Back Up"), systemImage: "archivebox")
					}
					Button {
						_chooseBackup()
					} label: {
						Label(.localized("Restore"), systemImage: "clock.arrow.circlepath")
					}
					Button(role: .destructive) {
						_confirmClearAll()
					} label: {
						Label(.localized("Clear All Data"), systemImage: "trash")
					}
				} footer: {
					Text(.localized("Close the app before changing its data, or it may write over your changes. Backups are saved in Vallum's Documents, under Backups."))
				}
				.disabled(_busyText != nil)
			}

			NBSection(.localized("Actions")) {
				Button {
					UIApplication.openApp(with: app.bundleID)
				} label: {
					Label(.localized("Open"), systemImage: "arrow.up.forward.app")
				}
				.disabled(app.isOffloaded)
				Button {} label: {
					Label(.localized("Uninstall"), systemImage: "trash")
				}
				.disabled(true)
			} footer: {
				Text(app.isOffloaded
					? .localized("This app was offloaded or removed, so only its data is left and it can't be opened. Uninstalling needs a pairing connection, which a later update adds.")
					: .localized("Uninstalling needs a pairing connection, which a later update adds."))
			}
		}
		.toolbar {
			ToolbarItem(placement: .confirmationAction) {
				Button(.localized("Done")) {
					_dismiss()
				}
			}
		}
		.overlay {
			if let busyText = _busyText {
				VStack(spacing: 10) {
					ProgressView()
					Text(busyText)
						.font(.footnote)
				}
				.padding(20)
				.background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
			}
		}
		.confirmationDialog(.localized("Restore Which Backup?"), isPresented: $_isChoosingBackup, titleVisibility: .visible) {
			ForEach(_backups, id: \.self) { backup in
				Button(_backupLabel(backup)) {
					_confirmRestore(backup)
				}
			}
			Button(.localized("Cancel"), role: .cancel) {}
		}
		.task {
			_icon = await AppIconProvider.icon(for: app.bundleID)
			await _model.loadSize(for: app)
		}
	}
}

// MARK: - Extension: data actions
extension InstalledAppDetailView {
	private var _appName: String {
		app.name ?? app.bundleID
	}

	private var _sources: [BackupSource] {
		guard let folder = app.dataContainer else { return [] }
		let groups = app.relatedGroups
			.filter { _includedGroups.contains($0) }
			.map { BackupSource(url: $0, archiveName: "Groups/" + $0.lastPathComponent) }
		return [BackupSource(url: folder, archiveName: "Data")] + groups
	}

	private var _folderList: String {
		_sources.map { $0.url.path }.joined(separator: "\n")
	}

	private static var _backupsFolder: URL {
		FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Backups", isDirectory: true)
	}

	private func _confirm(_ title: String, _ message: String, button: String, destructive: Bool = true, action: @escaping () -> Void) {
		UIAlertController.showAlert(
			title: title,
			message: message,
			actions: [
				UIAlertAction(title: .localized("Cancel"), style: .cancel),
				UIAlertAction(title: button, style: destructive ? .destructive : .default) { _ in action() },
			]
		)
	}

	private func _confirmClearCaches() {
		_confirm(
			.localized("Clear Caches for \(_appName)?"),
			.localized("This empties Library/Caches and tmp in:") + "\n\n" + _folderList + "\n\n" + .localized("Close the app first."),
			button: .localized("Clear Caches")
		) {
			_run(.localized("Clearing caches...")) { sources in
				for source in sources {
					try AppDataActions.clearCaches(in: source.url)
				}
				return nil
			}
		}
	}

	private func _confirmClearAll() {
		UIAlertController.showAlert(
			title: .localized("Clear All Data for \(_appName)?"),
			message: .localized("This empties Documents, Library and tmp in:") + "\n\n" + _folderList + "\n\n" + .localized("The app will start fresh. This can't be undone without a backup. Close the app first."),
			actions: [
				UIAlertAction(title: .localized("Cancel"), style: .cancel),
				UIAlertAction(title: .localized("Back Up, Then Clear"), style: .default) { _ in
					_run(.localized("Backing up and clearing...")) { sources in
						let backup = try AppDataActions.backup(sources, bundleID: app.bundleID, to: Self._backupsFolder, date: Date())
						for source in sources {
							try AppDataActions.clearAllData(in: source.url)
						}
						return .localized("Cleared. The backup is at") + " " + backup.lastPathComponent
					}
				},
				UIAlertAction(title: .localized("Clear Without Backup"), style: .destructive) { _ in
					_run(.localized("Clearing data...")) { sources in
						for source in sources {
							try AppDataActions.clearAllData(in: source.url)
						}
						return nil
					}
				},
			]
		)
	}

	private func _confirmBackUp() {
		_confirm(
			.localized("Back Up \(_appName)?"),
			.localized("This saves a copy of:") + "\n\n" + _folderList,
			button: .localized("Back Up"),
			destructive: false
		) {
			_run(.localized("Backing up...")) { sources in
				let backup = try AppDataActions.backup(sources, bundleID: app.bundleID, to: Self._backupsFolder, date: Date())
				return .localized("Saved as") + " Backups/\(app.bundleID)/\(backup.lastPathComponent)"
			}
		}
	}

	private func _chooseBackup() {
		let folder = Self._backupsFolder.appendingPathComponent(app.bundleID, isDirectory: true)
		let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
		_backups = names
			.filter { $0.hasSuffix(".zip") }
			.sorted(by: >)
			.map { folder.appendingPathComponent($0) }
		if _backups.isEmpty {
			UIAlertController.showAlertWithOk(title: .localized("No Backups"), message: .localized("Back up \(_appName) first, then you can restore it here."))
		} else {
			_isChoosingBackup = true
		}
	}

	private func _backupLabel(_ backup: URL) -> String {
		let size = (try? FileManager.default.attributesOfItem(atPath: backup.path))?[.size] as? NSNumber
		let sizeText = size.map { ByteCountFormatter.string(fromByteCount: $0.int64Value, countStyle: .file) } ?? ""
		return backup.deletingPathExtension().lastPathComponent + (sizeText.isEmpty ? "" : " (\(sizeText))")
	}

	private func _confirmRestore(_ backup: URL) {
		// Turn on the related App Groups this backup has data for, so they are restored too
		let groupsInBackup = (try? AppDataActions.groupNames(in: backup)) ?? []
		for group in app.relatedGroups where groupsInBackup.contains("Groups/" + group.lastPathComponent) {
			_includedGroups.insert(group)
		}
		_confirm(
			.localized("Restore \(_appName)?"),
			.localized("This replaces the data in:") + "\n\n" + _folderList + "\n\n" + .localized("with the backup from") + " " + backup.deletingPathExtension().lastPathComponent + ". " + .localized("Vallum backs up the current data before restoring. Close the app first."),
			button: .localized("Restore")
		) {
			_run(.localized("Restoring...")) { sources in
				let safety = try AppDataActions.restore(backup, into: sources, safetyDirectory: Self._backupsFolder, date: Date())
				return .localized("Restored. The data from before is saved as") + " Backups/\(app.bundleID)/\(safety.lastPathComponent)"
			}
		}
	}

	/// Gets access, runs the work off the main thread, then reports the result and refreshes the size
	private func _run(_ busyText: String, _ work: @escaping ([BackupSource]) throws -> String?) {
		let sources = _sources
		_busyText = busyText
		Task {
			var allowed = true
			for source in sources where !(await FileAccessCoordinator.shared.ensureAccess(to: source.url.path)) {
				allowed = false
			}
			guard allowed else {
				_busyText = nil
				UIAlertController.showAlertWithOk(title: .localized("No Access"), message: .localized("Vallum can't reach this app's data right now. Check Settings > Installed Apps."))
				return
			}
			let result: Result<String?, Error> = await Task.detached(priority: .userInitiated) {
				Result { try work(sources) }
			}.value
			_busyText = nil
			switch result {
			case .success(let message):
				if let message {
					UIAlertController.showAlertWithOk(title: _appName, message: message)
				}
			case .failure(let error):
				UIAlertController.showAlertWithOk(title: .localized("Something Went Wrong"), message: error.localizedDescription)
			}
			await _model.loadSize(for: app, force: true)
		}
	}
}
