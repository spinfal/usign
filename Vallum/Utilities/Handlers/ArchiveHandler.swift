//
//  ArchiveHandler.swift
//  Feather
//
//  Created by samara on 22.04.2025.
//

import Foundation
import UIKit.UIApplication
import Zip
import SwiftUI
import IDeviceSwift

final class ArchiveHandler: NSObject {
	@ObservedObject var viewModel: InstallerStatusViewModel
	
	private let _fileManager = FileManager.default
	private let _uuid = UUID().uuidString
	private var _payloadUrl: URL?
	
	private var _app: AppInfoPresentable
	/// Holds the Payload copy and Archive.ipa for this install
	let workDir: URL
	
	init(app: AppInfoPresentable, viewModel: InstallerStatusViewModel) {
		self.viewModel = viewModel
		self._app = app
		self.workDir = _fileManager.temporaryDirectory
			.appendingPathComponent("FeatherInstall_\(_uuid)", isDirectory: true)
		
		super.init()
	}
	
	func move() async throws {
		guard let appUrl = Storage.shared.getAppDirectory(for: _app) else {
			throw SigningFileHandlerError.appNotFound
		}
		
		let payloadUrl = workDir.appendingPathComponent("Payload")
		let movedAppURL = payloadUrl.appendingPathComponent(appUrl.lastPathComponent)

		try _fileManager.createDirectoryIfNeeded(at: payloadUrl)
		
		try _fileManager.copyItem(at: appUrl, to: movedAppURL)
		_payloadUrl = payloadUrl
	}
	
	func archive() async throws -> URL {
		return try await Task.detached(priority: .background) { [self] in
			guard let payloadUrl = await self._payloadUrl else {
				throw SigningFileHandlerError.appNotFound
			}
			
			let viewModel = await self.viewModel
			let zipUrl = self.workDir.appendingPathComponent("Archive.zip")
			let ipaUrl = self.workDir.appendingPathComponent("Archive.ipa")
			
			// Zip reports progress once per file, so only 1% steps are sent to the main thread
			let throttle = _ZipProgressThrottle()
			
			try await Zip.zipFiles(
				paths: [payloadUrl],
				zipFilePath: zipUrl,
				password: nil,
				compression: ZipCompression.allCases[ArchiveHandler.getCompressionLevel()],
				progress: { progress in
					throttle.lastSeen = progress
					guard progress >= 1 || progress - throttle.lastSent >= 0.01 else { return }
					throttle.lastSent = progress
					
					DispatchQueue.main.async {
						viewModel.packageProgress = progress
					}
				})
			
			// The last value Zip reported always reaches the view
			let lastSeen = throttle.lastSeen
			if lastSeen != throttle.lastSent {
				DispatchQueue.main.async {
					viewModel.packageProgress = lastSeen
				}
			}
			
			try FileManager.default.moveItem(at: zipUrl, to: ipaUrl)
			// Payload was only input for the zip, so delete it in the background
			InstallWorkDirCleaner.remove(payloadUrl)
			return ipaUrl
		}.value
	}
	
	func moveToArchive(_ package: URL, shouldOpen: Bool = false) async throws -> URL? {
		let appendingString = "\(_app.name!)_\(_app.version!)_\(Int(Date().timeIntervalSince1970)).ipa"
		let dest = _fileManager.archives.appendingPathComponent(appendingString)
		
		try? _fileManager.moveItem(
			at: package,
			to: dest
		)
		
		if shouldOpen {
			await MainActor.run {
				UIApplication.open(FileManager.default.archives.toSharedDocumentsURL()!)
			}
		}
		
		return dest
	}
	
	static func getCompressionLevel() -> Int {
		UserDefaults.standard.integer(forKey: "Feather.compressionLevel")
	}
}

/// Zip calls its progress closure serially on one thread, so plain stored values are enough.
private final class _ZipProgressThrottle {
	var lastSent = -1.0
	var lastSeen = -1.0
}

/// Deletes install work folders on one serial background queue, so removals never overlap.
enum InstallWorkDirCleaner {
	private static let _queue = DispatchQueue(label: "vallum.installWorkDirCleanup", qos: .utility)
	
	static func remove(_ url: URL) {
		_queue.async {
			try? FileManager.default.removeItem(at: url)
		}
	}
}
