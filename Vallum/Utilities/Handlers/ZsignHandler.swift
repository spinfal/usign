//
//  ZsignHandler.swift
//  Feather
//
//  Created by samara on 17.04.2025.
//

import Foundation
import CryptoKit
import Zsign
import UIKit

final class ZsignHandler {
    var hadError: Error?
	/// True when zsign stopped before signing anything, so the copy is not worth keeping
	private(set) var nothingSigned = false
	private var _appUrl: URL
	private var _options: Options
	private var _certificate: CertificatePair?
	
	init(
		appUrl: URL,
		options: Options = OptionsManager.shared.options,
		cert: CertificatePair? = nil
	) {
		self._appUrl = appUrl
		self._options = options
		self._certificate = cert
	}
	
	func disinject() async throws {
		guard !_options.disInjectionFiles.isEmpty else {
			return
		}
		
		let bundle = Bundle(url: _appUrl)
		let execPath = _appUrl.appendingPathComponent(bundle?.exec ?? "").relativePath
		
		if !Zsign.removeDylibs(appExecutable: execPath, using: _options.disInjectionFiles) {
			throw SigningFileHandlerError.disinjectFailed
		}
	}
	
	func sign() async throws {
		guard let cert = _certificate else {
			throw SigningFileHandlerError.missingCertifcate
		}
		
		let before = Self._machOFiles(in: _appUrl)
		let signed = Zsign.sign(
			appPath: _appUrl.relativePath,
			provisionPath: Storage.shared.getFile(.provision, from: cert)?.path ?? "",
			p12Path: Storage.shared.getFile(.certificate, from: cert)?.path ?? "",
			p12Password: cert.password ?? "",
			entitlementsPath: _options.appEntitlementsFile?.path ?? "",
			customIdentifier: _options.appIdentifier ?? "",
			customName: _options.appName ?? "",
			customVersion: _options.appVersion ?? "",
			removeProvision: !_options.removeProvisioning,
			// zsign calls this without checking for nil, so one must always be passed
			completion: { _ in }
		)
		(hadError, nothingSigned) = Self._signingError(signed: signed, before: before, in: _appUrl, adhoc: false)
	}
	
	func adhocSign() async throws {
		let before = Self._machOFiles(in: _appUrl)
		let signed = Zsign.sign(
			appPath: _appUrl.relativePath,
			entitlementsPath: _options.appEntitlementsFile?.path ?? "",
			customIdentifier: _options.appIdentifier ?? "",
			customName: _options.appName ?? "",
			customVersion: _options.appVersion ?? "",
			adhoc: true,
			removeProvision: !_options.removeProvisioning,
			// zsign calls this without checking for nil, so one must always be passed
			completion: { _ in }
		)
		(hadError, nothingSigned) = Self._signingError(signed: signed, before: before, in: _appUrl, adhoc: true)
	}
}

// MARK: - Failed files
// zsign keeps going when a file fails to sign but no longer says which files failed.
// With a certificate, a signed binary always ends up with different bytes, because the
// signature carries a fresh signing time. A file zsign could not sign is left as it was.
// So any binary whose contents did not change was not signed. Ad-hoc signatures have no
// signing time, so re-signing ad-hoc can give the same bytes, which is handled below.
extension ZsignHandler {
	private struct _FileState: Equatable {
		let size: UInt64
		let inode: UInt64
		let digest: SHA256.Digest?
	}
	
	/// Every Mach-O file zsign signs, keyed by its path inside the app.
	/// zsign skips paths containing ".dSYM" or "_WatchKitStub", so they are left out here too.
	private static func _machOFiles(in appUrl: URL) -> [String: _FileState] {
		let root = appUrl.standardizedFileURL.path
		var files: [String: _FileState] = [:]
		guard let enumerator = FileManager.default.enumerator(atPath: root) else { return files }
		while let relative = enumerator.nextObject() as? String {
			let path = (root as NSString).appendingPathComponent(relative)
			guard
				!relative.contains(".dSYM"),
				!relative.contains("_WatchKitStub"),
				let attributes = enumerator.fileAttributes,
				(attributes[.type] as? FileAttributeType) == .typeRegular,
				_isMachO(path)
			else {
				continue
			}
			files[relative] = _state(path, attributes)
		}
		return files
	}
	
	private static func _signingError(
		signed: Bool,
		before: [String: _FileState],
		in appUrl: URL,
		adhoc: Bool
	) -> (error: Error?, nothingSigned: Bool) {
		let root = appUrl.standardizedFileURL.path
		var unchanged = 0
		var unsigned: [String] = []
		for (relative, state) in before {
			let path = (root as NSString).appendingPathComponent(relative)
			// zsign never deletes binaries, so a missing one means a failed rewrite
			guard let attributes = try? FileManager.default.attributesOfItem(atPath: path) else {
				unsigned.append(relative)
				continue
			}
			guard _state(path, attributes) == state else { continue }
			unchanged += 1
			// Ad-hoc output can match the input byte for byte, so only a missing signature counts
			if adhoc && Zsign.checkSigned(appExecutable: path) { continue }
			unsigned.append(relative)
		}
		let list = unsigned.sorted().joined(separator: "\n")
		
		if !signed {
			let nothingSigned = before.isEmpty || unchanged == before.count
			let message: String
			if nothingSigned {
				// Listing every binary here would hide the real cause
				message = adhoc
					? String.localized("The app could not be signed.")
					: String.localized("The app could not be signed. Check the certificate and try again.")
			} else {
				let base = String.localized("Signing did not finish. Check the logs for details.")
				message = list.isEmpty ? base : base + "\n\n" + list
			}
			return (_error(message), nothingSigned)
		}
		guard !unsigned.isEmpty else { return (nil, false) }
		let intro = String.localized("These files could not be signed. The app was still saved to the Library, but it may not install or open:")
		return (_error(intro + "\n\n" + list), false)
	}
	
	private static func _error(_ message: String) -> NSError {
		NSError(domain: "Failed to Sign", code: -1, userInfo: [NSLocalizedDescriptionKey: message])
	}
	
	private static func _state(_ path: String, _ attributes: [FileAttributeKey: Any]) -> _FileState {
		_FileState(
			size: (attributes[.size] as? NSNumber)?.uint64Value ?? 0,
			inode: (attributes[.systemFileNumber] as? NSNumber)?.uint64Value ?? 0,
			digest: _digest(path)
		)
	}
	
	/// Reads through the page cache, so it sees what zsign wrote through its memory map
	private static func _digest(_ path: String) -> SHA256.Digest? {
		guard let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: .alwaysMapped) else { return nil }
		return SHA256.hash(data: data)
	}
	
	/// The magic numbers zsign checks: thin and fat Mach-O, in either byte order. A fat header
	/// also needs a sane architecture count, since Java class files start with the same bytes.
	private static func _isMachO(_ path: String) -> Bool {
		guard let handle = FileHandle(forReadingAtPath: path) else { return false }
		defer { try? handle.close() }
		guard let data = try? handle.read(upToCount: 8), data.count >= 4 else { return false }
		let magic = data.withUnsafeBytes { UInt32(littleEndian: $0.loadUnaligned(as: UInt32.self)) }
		switch magic {
		case 0xfeedface, 0xcefaedfe, 0xfeedfacf, 0xcffaedfe:
			return true
		case 0xcafebabe, 0xbebafeca:
			guard data.count == 8 else { return false }
			let raw = data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self) }
			// 0xbebafeca is CA FE BA BE on disk, the usual big-endian fat header
			let count = magic == 0xbebafeca ? UInt32(bigEndian: raw) : UInt32(littleEndian: raw)
			return count > 0 && count < 45
		default:
			return false
		}
	}
}
