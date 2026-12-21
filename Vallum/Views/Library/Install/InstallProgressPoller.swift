//
//  InstallProgressPoller.swift
//  Vallum
//
//  Watches iOS install progress for the install sheets without blocking the main thread.
//

import Foundation
import OSLog
import IDeviceSwift

/// Same LaunchServices query as NimbleKit's UIApplication.installProgress, but in a plain enum
/// so it runs on the calling thread instead of the main actor.
enum InstallProgressProbe {
	private static func _decode(_ base64: String) -> String? {
		guard let data = Data(base64Encoded: base64) else { return nil }
		return String(data: data, encoding: .utf8)
	}

	// installProgressForBundleID:makeSynchronous:
	private static let _progressSelector: Selector? = _decode(
		"aW5zdGFsbFByb2dyZXNzRm9yQnVuZGxlSUQ6bWFrZVN5bmNocm9ub3VzOg=="
	).map { NSSelectorFromString($0) }

	// LSApplicationWorkspace.defaultWorkspace is a singleton, so it is looked up once
	private static let _workspace: AnyObject? = {
		guard
			let className = _decode("TFNBcHBsaWNhdGlvbldvcmtzcGFjZQ=="),
			let defaultSelector = _decode("ZGVmYXVsdFdvcmtzcGFjZQ=="),
			let workspaceClass = NSClassFromString(className) as? NSObject.Type,
			let workspace = workspaceClass.perform(NSSelectorFromString(defaultSelector))?.takeUnretainedValue()
		else { return nil }
		return workspace
	}()

	/// Returns install progress for a bundle identifier (0.0 to 1.0)
	static func fraction(for identifier: String) -> Double? {
		guard
			let workspace = _workspace,
			let progressSelector = _progressSelector
		else { return nil }

		// Off the main thread nothing drains autoreleased results per sample, so this pool does
		return autoreleasepool { () -> Double? in
			let synchronous = true
			let result = workspace.perform(
				progressSelector,
				with: identifier,
				with: synchronous
			)?.takeUnretainedValue()

			if let number = result as? Progress {
				return number.fractionCompleted
			}

			return nil
		}
	}
}

/// Shared by InstallPreviewView and BulkInstallProgressView.
enum InstallProgressPoller {
	/// 50 ms keeps a short installd window on small apps from slipping between samples
	private static let _interval: UInt64 = 50_000_000

	static func normalize(_ rawProgress: Double) -> Double {
		min(1.0, max(0.0, (rawProgress - 0.6) / 0.3))
	}

	static func start(
		bundleID: String,
		viewModel: InstallerStatusViewModel
	) -> Task<Void, Never> {
		Task.detached(priority: .background) {
			var hasStarted = false
			var lastRawProgress = -1.0

			while !Task.isCancelled {
				let rawProgress = InstallProgressProbe.fraction(for: bundleID) ?? 0.0

				if rawProgress > 0 {
					hasStarted = true
				}

				let progress = hasStarted
					? InstallProgressPoller.normalize(rawProgress)
					: 0.0

				if rawProgress != lastRawProgress {
					lastRawProgress = rawProgress
					Logger.misc.info("Install progress for \(bundleID): \(progress) - \(rawProgress)")
				}

				// Publishing only real changes avoids a view refresh on every sample
				await MainActor.run {
					if viewModel.installProgress != progress {
						viewModel.installProgress = progress
					}
				}

				if hasStarted && rawProgress == 0 {
					await MainActor.run {
						viewModel.installProgress = 1.0
						viewModel.status = .completed(.success(()))
					}
					break
				}

				try? await Task.sleep(nanoseconds: InstallProgressPoller._interval)
			}
		}
	}
}
