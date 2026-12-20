//
//  LibraryInfoView.swift
//  Feather
//
//  Created by samara on 14.04.2025.
//

import SwiftUI
import NimbleViews
import Zsign

// MARK: - View
struct LibraryInfoView: View {
	var app: AppInfoPresentable
	
	// MARK: Body
    var body: some View {
		NBNavigationView(app.name ?? "", displayMode: .inline) {
			LibraryInfoContent(app: app)
				.toolbar {
					NBToolbarButton(role: .close)
				}
		}
    }
}

// MARK: - Content
/// The app info list, shared by the info sheet and the Library detail column.
/// `leading` is shown between the app icon and the info sections.
struct LibraryInfoContent<Leading: View>: View {
	var app: AppInfoPresentable
	var leading: Leading
	@State private var _minimumOSVersion: String?
	
	init(app: AppInfoPresentable, @ViewBuilder leading: () -> Leading) {
		self.app = app
		self.leading = leading()
	}
	
	var body: some View {
		List {
			Section {} header: {
				FRAppIconView(app: app)
					.frame(maxWidth: .infinity, alignment: .center)
			}
			
			leading
			
			_infoSection(for: app)
			_certSection(for: app)
			_bundleSection(for: app)
			_executableSection(for: app)
			
			Section {
				Button(.localized("Open App Files"), systemImage: "folder") {
					UIApplication.open(Storage.shared.getUuidDirectory(for: app)!.toSharedDocumentsURL()!)
				}
			}
		}
		.task(id: app.uuid) { _readMinimumOSVersion(for: app) }
	}
}

extension LibraryInfoContent where Leading == EmptyView {
	init(app: AppInfoPresentable) {
		self.init(app: app) { EmptyView() }
	}
}

// MARK: - Extension: View
extension LibraryInfoContent {
	@ViewBuilder
	private func _infoSection(for app: AppInfoPresentable) -> some View {
		NBSection(.localized("Info")) {
			if let name = app.name {
				_infoCell(.localized("Name"), desc: name)
			}
			
			if let ver = app.version {
				_infoCell(.localized("Version"), desc: ver)
			}
			
			if let minimumOSVersion = _minimumOSVersion {
				_infoCell(.localized("Minimum OS"), desc: minimumOSVersion)
			}
			
			if let id = app.identifier {
				_infoCell(.localized("Identifier"), desc: id)
			}
			
			if let date = app.date {
				_infoCell(.localized("Date Added"), desc: date.formatted())
			}
		}
	}
	
	@ViewBuilder
	private func _certSection(for app: AppInfoPresentable) -> some View {
		if let cert = Storage.shared.getCertificate(from: app) {
			NBSection(.localized("Certificate")) {
				CertificatesCellView(
					cert: cert
				)
			}
		}
	}
	
	@ViewBuilder
	private func _bundleSection(for app: AppInfoPresentable) -> some View {
		NBSection(.localized("Bundle")) {
			NavigationLink(.localized("Alternative Icons")) {
				SigningAlternativeIconView(app: app, appIcon: .constant(nil), isModifing: .constant(false))
			}
			NavigationLink(.localized("Frameworks & PlugIns")) {
				SigningFrameworksView(app: app, options: .constant(nil))
			}
		}
	}
	
	@ViewBuilder
	private func _executableSection(for app: AppInfoPresentable) -> some View {
		NBSection(.localized("Executable")) {
			NavigationLink(.localized("Dylibs")) {
				SigningDylibView(app: app, options: .constant(nil))
			}
		}
	}
	
	@ViewBuilder
	private func _infoCell(_ title: String, desc: String) -> some View {
		LabeledContent(title) {
			Text(desc)
		}
	}
	
	// From upstream PR #141 by Am1nCmd
	private func _readMinimumOSVersion(for app: AppInfoPresentable) {
		guard
			let appDirectory = Storage.shared.getAppDirectory(for: app),
			let infoPlist = NSDictionary(contentsOf: appDirectory.appendingPathComponent("Info.plist")),
			let minimumOSVersion = infoPlist["MinimumOSVersion"] as? String
		else {
			_minimumOSVersion = nil
			return
		}
		_minimumOSVersion = minimumOSVersion
	}
}
