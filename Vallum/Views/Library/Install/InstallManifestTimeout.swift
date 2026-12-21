//
//  InstallManifestTimeout.swift
//  Vallum
//
//  Stops an install that sits at Ready because iOS never asked for the manifest.
//  Upstream Ksign issue #159.
//

import Foundation
import IDeviceSwift

enum InstallManifestTimeoutError: LocalizedError {
	case noManifestRequest

	var errorDescription: String? {
		.localized("iOS never connected to Vallum, so the install was stopped. The local server's certificate may have expired or may not be trusted. Try another installation method in Settings > Installation.")
	}
}

enum InstallManifestTimeout {
	/// How long to wait at Ready before giving up. Long enough to tap Install on the web page.
	static let seconds: Double = 60

	/// Marks the install as broken if it is still at Ready after `seconds`.
	/// Cancel the returned task as soon as the status moves on.
	static func start(for viewModel: InstallerStatusViewModel) -> Task<Void, Never> {
		Task { @MainActor in
			try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
			guard !Task.isCancelled, case .ready = viewModel.status else { return }
			viewModel.status = .broken(InstallManifestTimeoutError.noManifestRequest)
		}
	}
}
