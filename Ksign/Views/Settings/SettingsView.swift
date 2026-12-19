//
//  SettingsView.swift
//  Feather
//
//  Created by samara on 10.04.2025.
//

import SwiftUI
import NimbleViews

// MARK: - Page
/// Settings pages shown in the detail column (wide screens) or pushed (compact width)
fileprivate enum SettingsPage: Hashable {
	case about, appIcon, appearance, certificates, logs, appFeatures, signingOptions, archive, installation, reset
}

// MARK: - View
struct SettingsView: View {
	@Environment(\.horizontalSizeClass) private var _horizontalSizeClass
	@State private var _page: SettingsPage?
	/// Page picked automatically for the wide layout, cleared again when folding
	@State private var _autoSelectedPage: SettingsPage?
    @AppStorage("feather.selectedCert") private var _storedSelectedCert: Int = 0
    @FetchRequest(
        entity: CertificatePair.entity(),
        sortDescriptors: [NSSortDescriptor(keyPath: \CertificatePair.date, ascending: false)],
        animation: .snappy
    ) private var _certificates: FetchedResults<CertificatePair>
    
    private var selectedCertificate: CertificatePair? {
        guard
            _storedSelectedCert >= 0,
            _storedSelectedCert < _certificates.count
        else {
            return nil
        }
        return _certificates[_storedSelectedCert]
    }
    
    
	private let _donationsUrl = "https://github.com/sponsors/nyasami"
	private let _githubUrl = "https://github.com/nyasami/ksign"
    private let _discordUrl = "https://discord.gg/sfbZfQzVdQ"
	// MARK: Body
    var body: some View {
		NavigationSplitView {
			List(selection: $_page) {
//				#if !NIGHTLY && !DEBUG
				SettingsDonationCellView(site: _donationsUrl)
//				#endif
				
				_feedback()
				
				Section {
                    NavigationLink(value: SettingsPage.appIcon) {
                        Label(.localized("App Icon"), systemImage: "app.badge")
                    }
					NavigationLink(value: SettingsPage.appearance) {
                        Label(.localized("Appearance"), systemImage: "paintbrush")
                    }
				}
                
                NBSection(.localized("Certificates")) {
                    
                    if let cert = selectedCertificate {
                        CertificatesCellView(cert: cert)
                    } else {
                        Text(.localized("No Certificate"))
                            .font(.footnote)
                            .foregroundColor(.disabled())
                    }
                    NavigationLink(value: SettingsPage.certificates) {
                        Label(.localized("Certificates"), systemImage: "signature")
                    }
                 
                } footer: {
                    Text(.localized("Add and manage certificates used for signing applications."))
                }
				
				NBSection(.localized("Features")) {
                    NavigationLink(value: SettingsPage.logs) {
                        Label(.localized("Logs"), systemImage: "apple.terminal")
                    }
					NavigationLink(value: SettingsPage.appFeatures) {
                        Label(.localized("App Features"), systemImage: "sparkles")
                    }
					NavigationLink(value: SettingsPage.signingOptions) {
                        Label(.localized("Signing Options"), systemImage: "gear")
                    }
					NavigationLink(value: SettingsPage.archive) {
                        Label(.localized("Archive & Extraction"), systemImage: "archivebox")
                    }
					NavigationLink(value: SettingsPage.installation) {
                        Label(.localized("Installation"), systemImage: "server.rack")
                    }
				}
				
				_directories()
                
                Section {
                    NavigationLink(value: SettingsPage.reset) {
                        Label(.localized("Reset"), systemImage: "trash")
                    }
                } footer: {
                    Text("Reset the applications sources, certificates, apps, and general contents.")
                }

            }
			.listStyle(.insetGrouped)
			.navigationTitle(.localized("Settings"))
		} detail: {
			NavigationStack {
				_destination(for: _page)
			}
			.id(_page)
        }
		.onAppear { _selectFirstPageIfWide() }
		.onChange(of: _horizontalSizeClass) { sizeClass in
			// Folding must show the Settings menu, not a page the user never picked
			if sizeClass == .compact, _page != nil, _page == _autoSelectedPage {
				_page = nil
			}
			_selectFirstPageIfWide()
		}
		.onChange(of: _page) { page in
			if page != _autoSelectedPage {
				_autoSelectedPage = nil
			}
		}
    }
}

// MARK: - View extension
extension SettingsView {
	/// Wide screens always show a page. Compact width must not, or a page would be pushed at launch.
	private func _selectFirstPageIfWide() {
		if _horizontalSizeClass == .regular && _page == nil {
			_autoSelectedPage = .appIcon
			_page = .appIcon
		}
	}
	
	@ViewBuilder
	private func _destination(for page: SettingsPage?) -> some View {
		switch page {
		case .about: AboutNyaView()
		case .appIcon: AppIconView()
		case .appearance: AppearanceView()
		case .certificates: CertificatesView()
		case .logs: LogsView(manager: LogsManager.shared)
		case .appFeatures: AppFeaturesView()
		case .signingOptions: ConfigurationView()
		case .archive: ArchiveView()
		case .installation: InstallationView()
		case .reset: ResetView()
		case nil: EmptyView()
		}
	}
	

	@ViewBuilder
	private func _feedback() -> some View {
		Section {
			NavigationLink(value: SettingsPage.about) {
                Label(.localized("About"), systemImage: "info.circle")
            }
			Button(.localized("Telegram Channel"), systemImage: "paperplane.circle") {
				UIApplication.open("https://t.me/KhoinDNS")
			}
			Button(.localized("GitHub Repository"), systemImage: "safari") {
				UIApplication.open(_githubUrl)
			}
            Button(.localized("Discord Server"), systemImage: "safari") {
                UIApplication.open(_discordUrl)
            }
		}
	}
	
	@ViewBuilder
	private func _directories() -> some View {
		NBSection(.localized("Misc")) {
			Button(.localized("Open Documents"), systemImage: "folder") {
				UIApplication.open(URL.documentsDirectory.toSharedDocumentsURL()!)
			}
			Button(.localized("Open Archives"), systemImage: "folder") {
				UIApplication.open(FileManager.default.archives.toSharedDocumentsURL()!)
			}
		} footer: {
			Text(.localized("All of Ksign files except certificates are contained in the documents directory, here are some quick links to these."))
		}
	}
}
