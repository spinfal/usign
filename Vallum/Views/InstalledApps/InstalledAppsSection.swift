//
//  InstalledAppsSection.swift
//  Vallum
//

import SwiftUI
import NimbleViews
import InstalledAppsCore

enum InstalledAppsFilter: String, CaseIterable {
	case user
	case system
	case all
	
	static let storageKey = "Vallum.installedApps.filter"
	
	var title: String {
		switch self {
		case .user: return .localized("User Apps")
		case .system: return .localized("System Apps")
		case .all: return .localized("All Apps")
		}
	}
	
	func includes(_ app: InstalledApp) -> Bool {
		switch self {
		case .user: return !app.isSystem
		case .system: return app.isSystem
		case .all: return true
		}
	}
}

/// The Installed segment of the Library. Probes nothing until the user has opted in.
struct InstalledAppsSection: View {
	let searchText: String
	
	@ObservedObject private var _model = InstalledAppsViewModel.shared
	@ObservedObject private var _access = FileAccessCoordinator.shared
	@AppStorage(InstalledAppsFilter.storageKey) private var _filterRawValue = InstalledAppsFilter.user.rawValue
	@State private var _selectedApp: InstalledApp?
	@State private var _isSetupPresenting = false
	
	var body: some View {
		List {
			if !_access.isAnyEnabled {
				_setUpPrompt()
			} else {
				NBSection(.localized("Installed"), secondary: _apps.count.description) {
					ForEach(_apps) { app in
						InstalledAppRow(app: app, size: _model.sizes[app.bundleID])
							.onTapGesture {
								_selectedApp = app
							}
							.task(id: app.bundleID) {
								await _model.loadSize(for: app)
							}
					}
				} footer: {
					Text(_statusText)
				}
			}
		}
		.listStyle(.plain)
		.overlay {
			if _access.isAnyEnabled && _model.isLoading && _model.apps.isEmpty {
				ProgressView()
			}
		}
		.refreshable {
			await _model.reload()
		}
		.task {
			if _access.isAnyEnabled && !_model.hasLoaded {
				await _model.reload()
			}
		}
		.sheet(item: $_selectedApp) { app in
			NavigationStack {
				InstalledAppDetailView(app: app)
			}
		}
		.sheet(isPresented: $_isSetupPresenting, onDismiss: {
			if _access.isAnyEnabled {
				Task { await _model.reload() }
			}
		}) {
			NavigationStack {
				InstalledAppsSetupView()
			}
		}
	}
	
	private var _filter: InstalledAppsFilter {
		InstalledAppsFilter(rawValue: _filterRawValue) ?? .user
	}
	
	private var _apps: [InstalledApp] {
		_model.apps.filter { app in
			guard _filter.includes(app) else { return false }
			guard !searchText.isEmpty else { return true }
			return (app.name?.localizedCaseInsensitiveContains(searchText) ?? false)
				|| app.bundleID.localizedCaseInsensitiveContains(searchText)
		}
	}
	
	private var _statusText: String {
		if let error = _model.loadError {
			return error
		}
		switch _access.activeMethod {
		case .tokens: return .localized("Data access: blobswap tokens")
		case .hotd0g: return .localized("Data access: hotd0g")
		case .worseQuery: return .localized("Data access: worse_query")
		case nil: return _access.isProbing ? .localized("Checking data access...") : .localized("No data access method works right now. Check Settings > Installed Apps.")
		}
	}
	
	@ViewBuilder
	private func _setUpPrompt() -> some View {
		Section {
			VStack(alignment: .leading, spacing: 10) {
				Text(.localized("See the apps on this device"))
					.font(.headline)
				Text(.localized("Vallum can list the apps on this device and show, clear, back up and restore their data. It uses bugs in iOS to do this, so it stays off until you set it up."))
					.font(.subheadline)
					.foregroundStyle(.secondary)
				Button(.localized("Set Up")) {
					_isSetupPresenting = true
				}
				.buttonStyle(.borderedProminent)
			}
			.padding(.vertical, 8)
		}
	}
}
