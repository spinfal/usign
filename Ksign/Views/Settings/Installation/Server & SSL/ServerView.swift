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
	@AppStorage(ServerInstaller.manifestServerKey) private var _manifestServer: String = ""
	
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
			} footer: {
				Text(_serverMethod == 1
					? .localized("Semi Local needs no certificate. iOS gets the install manifest from uSign's manifest service over the internet, and the app itself installs straight from this device.")
					: .localized("Fully Local works offline, but this device has to trust a certificate uSign makes (see below)."))
			}
			
			Section {
				TextField(ServerInstaller.defaultManifestServer, text: $_manifestServer)
					.keyboardType(.URL)
					.textInputAutocapitalization(.never)
					.autocorrectionDisabled()
			} header: {
				Text(.localized("Manifest Service"))
			} footer: {
				Text(.localized("Used by Semi Local. Leave empty for the default. Only change this if you run your own copy of the service."))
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
				Text(.localized("Fully Local installs need this device to trust a certificate uSign made on it. Tap Install Local Certificate and allow the download in Safari. Then go to Settings, General, VPN & Device Management to install it, and turn it on in Settings, General, About, Certificate Trust Settings. The certificate only works for this device's own local server."))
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
				message: .localized("A new certificate was made. Install and trust it again, then restart uSign. You can remove the old one in Settings, General, VPN & Device Management.")
			)
		} catch {
			UIAlertController.showAlertWithOk(
				title: .localized("Local Certificate"),
				message: error.localizedDescription
			)
		}
	}
}
