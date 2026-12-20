//
//  InstallManifestTimeout.swift
//  usign
//
//  Stops an install that sits at Ready because iOS never asked for the manifest.
//  Upstream Ksign issue #159.
//

import Foundation
import IDeviceSwift

enum InstallManifestTimeoutError: LocalizedError {
	case noManifestRequest

	var errorDescription: String? {
		.localized("iOS never asked for the install manifest, so the install was stopped. The local server's certificate may be expired or untrusted. Try a different installation method in Settings, under Installation.")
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
