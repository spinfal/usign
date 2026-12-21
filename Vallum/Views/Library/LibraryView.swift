//
//  ContentView.swift
//  Feather
//
//  Created by samara on 10.04.2025.
//

import SwiftUI
import CoreData
import NimbleViews

// MARK: - View
struct LibraryView: View {
	@StateObject var downloadManager = DownloadManager.shared
	@Environment(\.horizontalSizeClass) private var _horizontalSizeClass
	
	@State private var _selectedInfoAppPresenting: AnyApp?
	@State private var _selectedSigningAppPresenting: AnyApp?
	@State private var _selectedInstallAppPresenting: AnyApp?
	@State private var _selectedAppDylibsPresenting: AnyApp?
	@State private var _isBulkSigningPresenting = false
    @State private var _isBulkInstallingPresenting = false
	@State private var _isImportingPresenting = false
	@State private var _isDownloadingPresenting = false

	@State private var _alertDownloadString: String = "" // for _isDownloadingPresenting
	@State private var _searchText = ""
	@State private var _selectedTab: Int = 0 // 0 for Downloaded, 1 for Signed, 2 for Installed
	@AppStorage(InstalledAppsFilter.storageKey) private var _installedFilterRawValue = InstalledAppsFilter.user.rawValue
	
	// MARK: Detail (wide screens)
	@State private var _selectedDetailAppID: String?
	@State private var _showsDetailWhenCompact = false
	
	// MARK: Edit Mode
    @State private var _isEditMode: EditMode = .inactive
	@State private var _selectedApps: Set<String> = []
	
	@Namespace private var _namespace
	
	private func filteredAndSortedApps<T: NSManagedObject & AppInfoPresentable>(from apps: FetchedResults<T>) -> [T] {
		if _searchText.isEmpty {
			return Array(apps)
		}
		return apps.filter { $0.name?.localizedCaseInsensitiveContains(_searchText) ?? false }
	}
	
	private var _filteredSignedApps: [Signed] {
		filteredAndSortedApps(from: _signedApps)
	}
	
	private var _filteredImportedApps: [Imported] {
		filteredAndSortedApps(from: _importedApps)
	}
	
	/// Looked up fresh on every render so a deleted app is never shown
	private var _selectedDetailApp: AppInfoPresentable? {
		guard let id = _selectedDetailAppID else { return nil }
		return (_importedApps.first(where: { $0.uuid == id }) as AppInfoPresentable?)
			?? (_signedApps.first(where: { $0.uuid == id }) as AppInfoPresentable?)
	}
	
	// MARK: Fetch
	@FetchRequest(
		entity: Signed.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \Signed.date, ascending: false)],
		animation: .snappy
	) private var _signedApps: FetchedResults<Signed>
	
	@FetchRequest(
		entity: Imported.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \Imported.date, ascending: false)],
		animation: .snappy
	) private var _importedApps: FetchedResults<Imported>
	
	// MARK: Body
    var body: some View {
		// Filtered once per render instead of once per use
		let importedApps = _filteredImportedApps
		let signedApps = _filteredSignedApps
		_splitView {
			VStack(spacing: 0) {
				Picker("", selection: $_selectedTab) {
					// Narrow screens get short names so three segments fit. Wide layouts have room for "Apps"
					if _horizontalSizeClass == .regular {
						Text(.localized("Downloaded Apps")).tag(0)
						Text(.localized("Signed Apps")).tag(1)
						Text(.localized("Installed Apps")).tag(2)
					} else {
						Text(.localized("Downloaded")).tag(0)
						Text(.localized("Signed")).tag(1)
						Text(.localized("Installed")).tag(2)
					}
				}
				.pickerStyle(SegmentedPickerStyle())
				.padding(.horizontal)
				.padding(.vertical, 8)
				
				if _selectedTab == 2 {
					InstalledAppsSection(searchText: _searchText)
				} else {
					List {
						if _selectedTab == 0 {
							NBSection(
								.localized("Downloaded Apps"),
								secondary: importedApps.count.description
							) {
								ForEach(importedApps, id: \.uuid) { app in
									LibraryCellView(
										app: app,
										selectedInfoAppPresenting: $_selectedInfoAppPresenting,
										selectedSigningAppPresenting: $_selectedSigningAppPresenting,
										selectedInstallAppPresenting: $_selectedInstallAppPresenting,
										selectedAppDylibsPresenting: $_selectedAppDylibsPresenting,
										selectedApps: $_selectedApps,
										selectedDetailAppID: $_selectedDetailAppID,
										usesDetailColumn: _horizontalSizeClass == .regular
									)
									.compatMatchedTransitionSource(id: app.uuid ?? "", ns: _namespace)
								}
							}
						} else {
							NBSection(
								.localized("Signed Apps"),
								secondary: signedApps.count.description
							) {
								ForEach(signedApps, id: \.uuid) { app in
									LibraryCellView(
										app: app,
										selectedInfoAppPresenting: $_selectedInfoAppPresenting,
										selectedSigningAppPresenting: $_selectedSigningAppPresenting,
										selectedInstallAppPresenting: $_selectedInstallAppPresenting,
										selectedAppDylibsPresenting: $_selectedAppDylibsPresenting,
										selectedApps: $_selectedApps,
										selectedDetailAppID: $_selectedDetailAppID,
										usesDetailColumn: _horizontalSizeClass == .regular
									)
									.compatMatchedTransitionSource(id: app.uuid ?? "", ns: _namespace)
								}
							}
						}
					}
					.listStyle(.plain)
				}
			}
			.navigationTitle(.localized("Library"))
			.searchable(text: $_searchText, placement: .platform())
            .overlay {
                if
                    _selectedTab != 2,
                    signedApps.isEmpty,
                    importedApps.isEmpty
                {
                    if #available(iOS 17, *) {
                        ContentUnavailableView {
                            Label(.localized("No Apps"), systemImage: "questionmark.app.fill")
                        } description: {
                            Text(.localized("Get started by importing your first IPA file."))
                        } actions: {
                            Menu {
                                _importActions()
                            } label: {
                                Text("Import").bg()
                            }
                        }
                    }
                }
            }
			.toolbar {
                if _selectedTab != 2 {
                    ToolbarItem(placement: .topBarLeading) {
                        EditButton()
                    }
                }
                if _selectedTab == 2 {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Picker(.localized("Show"), selection: $_installedFilterRawValue) {
                                ForEach(InstalledAppsFilter.allCases, id: \.self) { filter in
                                    Text(filter.title).tag(filter.rawValue)
                                }
                            }
                        } label: {
                            Image(systemName: "line.3.horizontal.decrease")
                        }
                    }
                } else if _isEditMode.isEditing {
					ToolbarItemGroup(placement: .topBarTrailing) {
                        if _selectedTab == 0 {
                            Button {
                                _isBulkSigningPresenting = true
                            } label: {
                                NBButton(.localized("Sign"), systemImage: "signature", style: .icon)
                            }
                            .disabled(_selectedApps.isEmpty)
                        } else {
                            Button {
                                _isBulkInstallingPresenting = true
                            } label: {
                                NBButton(.localized("Install"), systemImage: "square.and.arrow.down")
                            }
                            .disabled(_selectedApps.isEmpty)
                        }
						Button {
							_bulkDeleteSelectedApps()
						} label: {
							NBButton(.localized("Delete"), systemImage: "trash", style: .icon)
						}
						.disabled(_selectedApps.isEmpty)
					}
				} else {
					NBToolbarMenu(
						systemImage: "plus",
						style: .icon,
						placement: .topBarTrailing
					) {
                        _importActions()
                    }
				}
			}
            .environment(\.editMode, $_isEditMode)
		} detail: {
			if let app = _selectedDetailApp {
				// Own stack so Bundle and Executable pages get a back button, fresh for each app
				NavigationStack {
					LibraryDetailView(
						app: app,
						selectedSigningAppPresenting: $_selectedSigningAppPresenting,
						selectedInstallAppPresenting: $_selectedInstallAppPresenting,
						selectedAppDylibsPresenting: $_selectedAppDylibsPresenting,
						onDelete: {
							_selectedDetailAppID = nil
							_showsDetailWhenCompact = false
							Storage.shared.deleteApp(for: app)
						}
					)
				}
				.id(app.uuid)
			} else {
				_detailPlaceholder()
			}
		}
			.sheet(item: $_selectedInfoAppPresenting) { app in
				LibraryInfoView(app: app.base)
			}
			.sheet(item: $_selectedInstallAppPresenting) { app in
				InstallPreviewView(app: app.base, isSharing: app.archive)
					.presentationDetents([.height(200)])
					.presentationDragIndicator(.visible)			}
			.fullScreenCover(item: $_selectedSigningAppPresenting) { app in
				SigningView(app: app.base, signAndInstall: app.signAndInstall)
					.compatNavigationTransition(id: app.base.uuid ?? "", ns: _namespace)
			}
			.fullScreenCover(item: $_selectedAppDylibsPresenting) { app in
                DylibsView(app: app.base)
					.compatNavigationTransition(id: app.base.uuid ?? "", ns: _namespace)
			}
			.fullScreenCover(isPresented: $_isBulkSigningPresenting) {
				BulkSigningView(apps: _selectedApps.compactMap { id in
					(_importedApps.first(where: { $0.uuid == id }) as AppInfoPresentable?)
					?? (_signedApps.first(where: { $0.uuid == id }) as AppInfoPresentable?)
				})
				.compatNavigationTransition(id: _selectedApps.joined(separator: ","), ns: _namespace)
				.onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("vallum.bulkSigningFinished"))) { notification in
					_selectedTab = 1
				}
			}
            .sheet(isPresented: $_isBulkInstallingPresenting) {
                BulkInstallPreviewView(apps: _selectedApps.compactMap { id in
                    (_importedApps.first(where: { $0.uuid == id }) as AppInfoPresentable?)
                    ?? (_signedApps.first(where: { $0.uuid == id }) as AppInfoPresentable?)
                })
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
			.sheet(isPresented: $_isImportingPresenting) {
				FileImporterRepresentableView(
					allowedContentTypes:  [.ipa, .tipa],
					allowsMultipleSelection: true,
					onDocumentsPicked: { urls in
						guard !urls.isEmpty else { return }
						
						for ipas in urls {
							let id = "FeatherManualDownload_\(UUID().uuidString)"
							let dl = downloadManager.startArchive(from: ipas, id: id)
							downloadManager.handlePachageFile(url: ipas, dl: dl) { err in
								if let error = err {
									UIAlertController.showAlertWithOk(title: "Error", message: .localized("Whoops!, something went wrong when extracting the file. \nMaybe try switching the extraction library in the settings?"))
								}
							}
						}
					}
				)
			}
			.alert(.localized("Import from URL"), isPresented: $_isDownloadingPresenting) {
				TextField(.localized("URL"), text: $_alertDownloadString)
				Button(.localized("Cancel"), role: .cancel) {
					_alertDownloadString = ""
				}
				Button(.localized("OK")) {
					if let url = URL(string: _alertDownloadString) {
						_ = downloadManager.startDownload(from: url, id: "FeatherManualDownload_\(UUID().uuidString)")
					}
				}
			}
			.onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("feather.installApp"))) { notification in
                if let app = _signedApps.first {
                    _selectedInstallAppPresenting = AnyApp(base: app)
				}
			}
        .onChange(of: _selectedTab) { _ in
            if _selectedTab == 2 {
                _isEditMode = .inactive
            }
            _clearDetailSelectionIfMissing(in: _selectedTab == 0 ? _filteredImportedApps.map(\.uuid) : _filteredSignedApps.map(\.uuid))
        }
        .onChange(of: _importedApps.count) { _ in
            _clearDetailSelectionIfMissing(in: (_importedApps.map(\.uuid) + _signedApps.map(\.uuid)))
        }
        .onChange(of: _signedApps.count) { _ in
            _clearDetailSelectionIfMissing(in: (_importedApps.map(\.uuid) + _signedApps.map(\.uuid)))
        }
        .onChange(of: _horizontalSizeClass) { sizeClass in
            // Folding with an app selected shows its detail as a pushed page
            _showsDetailWhenCompact = sizeClass == .compact && _selectedDetailAppID != nil
        }
        .onChange(of: _isEditMode) { state in
            if !state.isEditing {
                DispatchQueue.main.asyncAfter(deadline: .now()) {
                    withAnimation{
                        _selectedApps.removeAll()
                    }
                }
            }
        }
    }
}

extension LibraryView {
	/// Split view that collapses to a stack on compact width (iPhone Duo cover display, regular iPhones)
	@ViewBuilder
	private func _splitView<Sidebar: View, Detail: View>(
		@ViewBuilder sidebar: () -> Sidebar,
		@ViewBuilder detail: () -> Detail
	) -> some View {
		if #available(iOS 17, *) {
			NavigationSplitView(preferredCompactColumn: Binding(
				// Without a selected app there is nothing to push, so stay on the list
				get: { _showsDetailWhenCompact && _selectedDetailApp != nil ? .detail : .sidebar },
				set: { _showsDetailWhenCompact = $0 == .detail }
			)) {
				sidebar()
			} detail: {
				detail()
			}
		} else {
			NavigationSplitView {
				sidebar()
			} detail: {
				detail()
			}
		}
	}
	
	@ViewBuilder
	private func _detailPlaceholder() -> some View {
		if #available(iOS 17, *) {
			ContentUnavailableView(.localized("Select an app"), systemImage: "square.grid.2x2")
		} else {
			Text(.localized("Select an app"))
				.foregroundColor(.secondary)
		}
	}
	
	private func _clearDetailSelectionIfMissing(in ids: [String?]) {
		guard let id = _selectedDetailAppID else { return }
		if !ids.contains(id) {
			_selectedDetailAppID = nil
			_showsDetailWhenCompact = false
		}
	}
	
    @ViewBuilder
    private func _importActions() -> some View {
        Button(.localized("Import from Files"), systemImage: "folder") {
            _isImportingPresenting = true
        }
        Button(.localized("Import from URL"), systemImage: "globe") {
            _isDownloadingPresenting = true
        }
    }
}


// MARK: - Extension: View (Edit Mode Functions)
extension LibraryView {
	private func _bulkDeleteSelectedApps() {
		let appsToDelete = _selectedApps
		
		withAnimation(.easeInOut(duration: 0.5)) {
			for appUUID in appsToDelete {
				if let signedApp = _signedApps.first(where: { $0.uuid == appUUID }) {
					Storage.shared.deleteApp(for: signedApp)
				} else if let importedApp = _importedApps.first(where: { $0.uuid == appUUID }) {
					Storage.shared.deleteApp(for: importedApp)
				}
			}
		}
		
		DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
			_selectedApps.removeAll()
		}
	}
}
