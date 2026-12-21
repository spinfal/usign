//
//  TabbarController.swift
//  feather
//
//  Created by samara on 5/17/24.
//  Copyright (c) 2024 Samara M (khcrysalis)
//

import SwiftUI
import NukeUI

@available(iOS 18, *)
struct ExtendedTabbarView: View {
	@Environment(\.horizontalSizeClass) var horizontalSizeClass
	@AppStorage("Feather.tabCustomization") var customization = TabViewCustomization()
	// Not observed here so source fetches do not re-render the root tab view
	private let viewModel = SourcesViewModel.shared
	
	@State private var _isAddingPresenting = false
	@State private var _selection: String = "tab.\(TabEnum.defaultTabs.first?.rawValue ?? TabEnum.library.rawValue)"
	
	@FetchRequest(
		entity: AltSource.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \AltSource.name, ascending: true)],
		animation: .snappy
	) private var _sources: FetchedResults<AltSource>
		
	var body: some View {
		TabView(selection: $_selection) {
			ForEach(TabEnum.defaultTabs, id: \.hashValue) { tab in
				Tab(tab.title, systemImage: tab.icon, value: "tab.\(tab.rawValue)") {
					TabEnum.view(for: tab)
				}
			}
			
			ForEach(TabEnum.customizableTabs, id: \.hashValue) { tab in
				Tab(tab.title, systemImage: tab.icon, value: "tab.\(tab.rawValue)") {
					TabEnum.view(for: tab)
				}
				.customizationID("tab.\(tab.rawValue)")
				.defaultVisibility(.hidden, for: .tabBar)
				.customizationBehavior(.reorderable, for: .tabBar, .sidebar)
				.hidden(horizontalSizeClass == .compact)
			}
			
			TabSection("Sources") {
				Tab(.localized("All Repositories"), systemImage: "globe.desk", value: "source.all") {
					NavigationStack {
						SourceAppsView(object: Array(_sources), viewModel: viewModel)
					}
				}
				
				ForEach(_sources, id: \.identifier) { source in
					Tab(value: "source.\(source.identifier ?? "")") {
						NavigationStack {
							SourceAppsView(object: [source], viewModel: viewModel)
						}
					} label: {
						_icon(source.name ?? .localized("Unknown"), iconUrl: source.iconURL)
					}
					.swipeActions {
						Button(String.localized("Delete"), systemImage: "trash", role: .destructive) {
							Storage.shared.deleteSource(for: source)
						}
					}
				}
			}
			.sectionActions {
				Button(.localized("Add Source"), systemImage: "plus") {
					_isAddingPresenting = true
				}
			}
			.defaultVisibility(.hidden, for: .tabBar)
			.hidden(horizontalSizeClass == .compact)
		}
		.tabViewStyle(.sidebarAdaptable)
		.tabViewCustomization($customization)
		#if DEBUG
		.onAppear {
			// Lets screenshot scripts open a tab: launch with -vallumInitialTab <TabEnum raw value>
			if let raw = UserDefaults.standard.string(forKey: "vallumInitialTab"), let tab = TabEnum(rawValue: raw) {
				_selection = "tab.\(tab.rawValue)"
			}
		}
		#endif
		.onChange(of: horizontalSizeClass) { _, newValue in
			if newValue == .compact && _isHiddenWhenCompact(_selection) {
				_selection = "tab.\(TabEnum.library.rawValue)"
			}
		}
		.onChange(of: _sources.count) {
			// The selected repo was deleted, so its tab no longer exists
			if _selection.hasPrefix("source."), _selection != "source.all",
			   !_sources.contains(where: { "source.\($0.identifier ?? "")" == _selection }) {
				_selection = "source.all"
			}
		}
		.sheet(isPresented: $_isAddingPresenting) {
			SourcesAddView()
				.presentationDetents([.medium])
		}
	}
	
	/// Tabs only shown in regular width (sidebar), so folding must move off them
	private func _isHiddenWhenCompact(_ selection: String) -> Bool {
		selection.hasPrefix("source.")
			|| TabEnum.customizableTabs.contains { selection == "tab.\($0.rawValue)" }
	}
	
	@ViewBuilder
	private func _icon(_ title: String, iconUrl: URL?) -> some View {
		Label {
			Text(title)
		} icon: {
			if let iconURL = iconUrl {
				LazyImage(url: iconURL) { state in
					if let image = state.image {
						image
					} else {
						standardIcon
					}
				}
				.processors([.resize(width: 14), .circle()])
			} else {
				standardIcon
			}
		}
	}

	
	var standardIcon: some View {
		Image(systemName: "app.dashed")
	}
}

