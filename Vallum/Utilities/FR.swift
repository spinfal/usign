//
//  FR.swift
//  Feather
//
//  Created by samara on 22.04.2025.
//

import Foundation.NSURL
import UIKit.UIImage
import Zsign
import NimbleJSON
import AltSourceKit
import IDeviceSwift

enum FR {
	static func handlePackageFile(
		_ ipa: URL,
		download: Download? = nil,
		completion: @escaping (Error?) -> Void
	) {
		Task.detached {
			let handler = AppFileHandler(file: ipa, download: download)
			
			do {
				try await handler.copy()
				try await handler.extract()
				try await handler.move()
				try await handler.addToDatabase()
                
                                try? await handler.clean()
				await MainActor.run {
					completion(nil)
				}
			} catch {
				try await handler.clean()
				await MainActor.run {
					completion(error)
				}
			}
		}
	}
	
	static func signPackageFile(
		_ app: AppInfoPresentable,
		using options: Options,
		icon: UIImage?,
		certificate: CertificatePair?,
		completion: @escaping (Error?) -> Void
	) {
		Task.detached {
			let handler = SigningHandler(app: app, options: options)
			if !options.onlyModify {
				handler.appCertificate = certificate
			}
			handler.appIcon = icon
			
			do {
				try await handler.copy()
				try await handler.modify()
                try? await handler.clean()
				
				await MainActor.run {
					completion(nil)
				}
			} catch {
				try? await handler.clean()
				await MainActor.run {
					completion(error)
				}
			}
		}
	}
	
	static func handleCertificateFiles(
		p12URL: URL,
		provisionURL: URL,
		p12Password: String,
		certificateName: String,
		completion: @escaping (Error?) -> Void
	) {
		Task.detached {
			let handler = CertificateFileHandler(
				key: p12URL,
				provision: provisionURL,
				password: p12Password,
				nickname: certificateName.isEmpty ? nil : certificateName
			)
			
			do {
				try await handler.copy()
				try await handler.addToDatabase()
				await MainActor.run {
					completion(nil)
				}
			} catch {
				await MainActor.run {
					completion(error)
				}
			}
		}
	}
	
	
	static func checkPasswordForCertificate(
		for key: URL,
		with password: String,
		using provision: URL
	) -> Bool {
		defer {
			password_check_fix_WHAT_THE_FUCK_free(provision.path)
		}
		
		password_check_fix_WHAT_THE_FUCK(provision.path)
		
		if (!p12_password_check(key.path, password)) {
			return false
		}
		
		return true
	}
	
	static func checkPasswordForCertificateData(
		p12Data: Data,
		provisionData: Data,
		password: String
	) -> Bool {
		let tempDir = FileManager.default.temporaryDirectory
		let tempP12 = tempDir.appendingPathComponent("temp_cert.p12")
		let tempProvision = tempDir.appendingPathComponent("temp_provision.mobileprovision")
		
		defer {
			try? FileManager.default.removeItem(at: tempP12)
			try? FileManager.default.removeItem(at: tempProvision)
		}
		
		do {
			try p12Data.write(to: tempP12)
			try provisionData.write(to: tempProvision)
			
			return checkPasswordForCertificate(for: tempP12, with: password, using: tempProvision)
		} catch {
			print("Error creating temporary files for password check: \(error)")
			return false
		}
	}
	
	static func movePairing(_ url: URL) {
		let fileManager = FileManager.default
		let dest = URL.documentsDirectory.appendingPathComponent("pairingFile.plist")

		try? fileManager.removeFileIfNeeded(at: dest)
		
		try? fileManager.copyItem(at: url, to: dest)
		
		HeartbeatManager.shared.start(true)
	}
	
	/// Shared folder, visible in the Files app. Only the public CA certificate goes here.
	static var serverDirectory: URL {
		URL.documentsDirectory.appendingPathComponent("App").appendingPathComponent("Server")
	}
	
	/// Private folder for the server certificate and key. Not shared with Files and not backed up.
	static var privateServerDirectory: URL {
		URL.applicationSupportDirectory.appendingPathComponent("Server")
	}
	
	/// The root CA the user installs and trusts for Fully Local installs
	static var localCertificateAuthorityURL: URL {
		serverDirectory.appendingPathComponent("Vallum Local CA.cer")
	}
	
	/// Makes a new on-device CA and server certificate for Fully Local installs.
	/// The user has to trust the new CA again afterwards.
	static func generateLocalSSLCertificates() throws {
		let pack = try LocalCertificateAuthority.generate()
		let fileManager = FileManager.default
		var privateDir = privateServerDirectory
		
		try fileManager.createDirectoryIfNeeded(at: privateDir)
		var noBackup = URLResourceValues()
		noBackup.isExcludedFromBackup = true
		try? privateDir.setResourceValues(noBackup)
		
		try pack.key.write(to: privateDir.appendingPathComponent("server.pem"), atomically: true, encoding: .utf8)
		try pack.cert.write(to: privateDir.appendingPathComponent("server.crt"), atomically: true, encoding: .utf8)
		try pack.commonName.write(to: privateDir.appendingPathComponent("commonName.txt"), atomically: true, encoding: .utf8)
		
		try fileManager.createDirectoryIfNeeded(at: serverDirectory)
		try pack.caDER.write(to: localCertificateAuthorityURL, options: .atomic)
		// Older builds kept the key in the shared folder
		for name in ["server.pem", "server.crt", "commonName.txt"] {
			try? fileManager.removeItem(at: serverDirectory.appendingPathComponent(name))
		}
	}
	
	/// Makes local certificates when they are missing, left over from backloop.dev, or close to expiry
	static func ensureLocalSSLCertificates() {
		let serverDir = privateServerDirectory
		let crtURL = serverDir.appendingPathComponent("server.crt")
		let commonName = try? String(contentsOf: serverDir.appendingPathComponent("commonName.txt"), encoding: .utf8)
			.trimmingCharacters(in: .whitespacesAndNewlines)
		let expiry = LocalCertificateAuthority.expiry(ofPEMCertificateAt: crtURL)
		
		let isOurs = commonName == LocalCertificateAuthority.commonName
			&& FileManager.default.fileExists(atPath: localCertificateAuthorityURL.path)
		let isFresh = (expiry ?? .distantPast) > Date().addingTimeInterval(7 * 24 * 60 * 60)
		guard !(isOurs && isFresh) else { return }
		
		do {
			try generateLocalSSLCertificates()
		} catch {
			print("Could not make local SSL certificates: \(error)")
		}
	}
	
	static func handleSource(
		_ urlString: String,
		competion: @escaping () -> Void
	) {
		guard let url = URL(string: urlString) else { return }
		
		NBFetchService().fetch<ASRepository>(from: url) { (result: Result<ASRepository, Error>) in
			switch result {
			case .success(let data):
				let id = data.id ?? url.absoluteString
				
				if !Storage.shared.sourceExists(id) {
					Storage.shared.addSource(url, repository: data, id: id) { _ in
						competion()
					}
				} else {
					DispatchQueue.main.async {
						UIAlertController.showAlertWithOk(title: "Error", message: "Repository already added.")
					}
				}
			case .failure(let error):
				DispatchQueue.main.async {
					UIAlertController.showAlertWithOk(title: "Error", message: error.localizedDescription)
				}
			}
		}
	}
}

private enum CertificateHandlerError: Error {
	case invalidCertificate
}
