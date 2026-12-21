//
//  ServerView.swift
//  Feather
//
//  Created by samara on 6.05.2025.
//

import SwiftUI
import NimbleJSON
import NimbleViews

struct ServerView: View {
	@AppStorage("Feather.ipFix") private var _ipFix: Bool = false
	@AppStorage("Feather.serverMethod") private var _serverMethod: Int = 1
	
	private let _serverMethods: [String] = [
		.localized("Fully Local"), 
		.localized("Semi Local")
	]
	
	
	var body: some View {
		Group {
			Section {
				Picker(.localized("Installation Type"), systemImage: "server.rack", selection: $_serverMethod) {
					ForEach(_serverMethods.indices, id: \.self) { index in
						Text(_serverMethods[index]).tag(index)
					}
				}
				Toggle(.localized("Only use localhost address"), systemImage: "lifepreserver", isOn: $_ipFix)
					.disabled(_serverMethod != 1)
			}
			
			Section {
				Button(.localized("Install Local Certificate"), systemImage: "checkmark.seal") {
					_installCertificateAuthority()
				}
				Button(.localized("Regenerate Local Certificate"), systemImage: "arrow.triangle.2.circlepath") {
					_regenerateCertificates()
				}
			} header: {
				Text(.localized("Fully Local Certificate"))
			} footer: {
				Text(.localized("Fully Local installs only work once this device trusts a certificate that Vallum creates. Tap Install Local Certificate and allow the download in Safari. Install it in Settings > General > VPN & Device Management, then turn on full trust in Settings > General > About > Certificate Trust Settings. The certificate is only valid for Vallum's own local server."))
			}
		}
		.onChange(of: _serverMethod) { _ in
			UIAlertController.showAlertWithRestart(
				title: .localized("Restart Required"),
				message: .localized("These changes require a restart of the app")
			)
		}
	}
	
	private func _installCertificateAuthority() {
		FR.ensureLocalSSLCertificates()
		do {
			try CertificateTrustServer.shared.openInSafari()
		} catch {
			UIAlertController.showAlertWithOk(
				title: .localized("Local Certificate"),
				message: error.localizedDescription
			)
		}
	}
	
	private func _regenerateCertificates() {
		do {
			try FR.generateLocalSSLCertificates()
			UINotificationFeedbackGenerator().notificationOccurred(.success)
			UIAlertController.showAlertWithOk(
				title: .localized("Local Certificate"),
				message: .localized("Vallum made a new certificate. Install and trust it again, then restart Vallum. You can remove the old one in Settings > General > VPN & Device Management.")
			)
		} catch {
			UIAlertController.showAlertWithOk(
				title: .localized("Local Certificate"),
				message: error.localizedDescription
			)
		}
	}
}
