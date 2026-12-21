//
//  Storage+Certificate.swift
//  Feather
//
//  Created by samara on 16.04.2025.
//

import CoreData
import UIKit.UIImpactFeedbackGenerator
import ZsignSwift

// MARK: - Class extension: certificate
extension Storage {
	func addCertificate(
		uuid: String,
		password: String? = nil,
		nickname: String? = nil,
		ppq: Bool = false,
		expiration: Date,
		completion: @escaping (Error?) -> Void
	) {
		let generator = UIImpactFeedbackGenerator(style: .light)
		
		let new = CertificatePair(context: context)
		new.uuid = uuid
		new.date = Date()
		new.password = password
		new.ppQCheck = ppq
		new.expiration = expiration
		new.nickname = nickname
		
        saveContext()
        generator.impactOccurred()
        completion(nil)
	}
    
    func revokagedCertificate(for cert: CertificatePair) {
        guard !cert.revoked else { return }
		print("Checking revokage for \(cert.nickname ?? "Unknown")")
        Zsign.checkRevokage(
            provisionPath: Storage.shared.getFile(.provision, from: cert)?.path ?? "",
            p12Path: Storage.shared.getFile(.certificate, from: cert)?.path ?? "",
            p12Password: cert.password ?? ""
        ) { (status, _, _) in
            if status == 1 {
                DispatchQueue.main.async {
                    cert.revoked = true
                    Storage.shared.saveContext()
                }
            }
        }
    }
    
    func getProvisionFileDecoded(for cert: CertificatePair) -> Certificate? {
        // A stat on the known file is much cheaper than listing the folder and decoding again
        if let uuid = cert.uuid,
           let cached = _ProvisionCache.shared.object(forKey: uuid as NSString),
           _ProvisionCache.modificationDate(of: cached.url) == cached.modified {
            return cached.value
        }

        guard let url = getFile(.provision, from: cert) else {
            if let uuid = cert.uuid {
                _ProvisionCache.shared.removeObject(forKey: uuid as NSString)
            }
            return nil
        }

        let read = CertificateReader(url)
        let decoded = read.decoded
        // Failures are not cached so a later read can still succeed
        if let decoded, let uuid = cert.uuid, let modified = _ProvisionCache.modificationDate(of: url) {
            _ProvisionCache.shared.setObject(_ProvisionCache.Box(decoded, url: url, modified: modified), forKey: uuid as NSString)
        }
        return decoded
    }

	func deleteCertificate(for cert: CertificatePair) {
		if let uuid = cert.uuid {
			_ProvisionCache.shared.removeObject(forKey: uuid as NSString)
		}
		do {
			if cert.p12Data == nil && cert.provisionData == nil {
				if let url = getUuidDirectory(for: cert) {
					try FileManager.default.removeItem(at: url)
				}
			}
			context.delete(cert)
			saveContext()
		} catch {
			print(error)
		}
	}
		
	enum FileRequest: String {
		case certificate = "p12"
		case provision = "mobileprovision"
	}
	
	func getFile(_ type: FileRequest, from cert: CertificatePair) -> URL? {
		guard let url = getUuidDirectory(for: cert) else {
			return nil
		}
		
		return FileManager.default.getPath(in: url, for: type.rawValue)
	}
	
	func getUuidDirectory(for cert: CertificatePair) -> URL? {
		guard let uuid = cert.uuid else {
			return nil
		}
		
		return FileManager.default.certificates(uuid)
	}
}

// MARK: - Provision cache
/// Decoded profiles by certificate uuid, so cells do not decode the plist on every appearance.
/// Entries are checked against the profile file's modification date, so a replaced or deleted file is read again.
private enum _ProvisionCache {
	final class Box {
		let value: Certificate
		let url: URL
		let modified: Date

		init(_ value: Certificate, url: URL, modified: Date) {
			self.value = value
			self.url = url
			self.modified = modified
		}
	}

	static let shared = NSCache<NSString, Box>()

	static func modificationDate(of url: URL) -> Date? {
		(try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
	}
}
