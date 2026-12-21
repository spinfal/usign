//
//  InstallPreview.swift
//  Feather
//
//  Created by samara on 22.04.2025.
//

import SwiftUI
import NimbleViews
import IDeviceSwift
import OSLog

// MARK: - View
struct InstallPreviewView: View {
	@Environment(\.dismiss) var dismiss
	
	// Sharing
	@AppStorage("Feather.useShareSheetForArchiving") private var _useShareSheet: Bool = false
	
	// Methods
    @AppStorage("Feather.installationMethod") private var _installationMethod: Int = 0
	@AppStorage("Feather.serverMethod") private var _serverMethod: Int = 1
	@State private var _isWebviewPresenting = false
    @State private var progressTask: Task<Void, Never>?
	@State private var _manifestTimeout: Task<Void, Never>?
	// Set once archive() returns, so a running zip is never deleted
	@State private var _workDir: URL?
	@State private var _installToken: _InstallSheetToken?
	
	var app: AppInfoPresentable
	@StateObject var viewModel: InstallerStatusViewModel
	@StateObject var installer: ServerInstaller
	@State var isSharing: Bool

	init(app: AppInfoPresentable, isSharing: Bool = false) {
		self.app = app
		self.isSharing = isSharing
        let method = UserDefaults.standard.integer(forKey: "Feather.installationMethod")
		let viewModel = InstallerStatusViewModel(isIdevice: method == 1)
		self._viewModel = StateObject(wrappedValue: viewModel)
		self._installer = StateObject(wrappedValue: ServerInstaller(app: app, viewModel: viewModel))
	}
	
	// MARK: Body
	var body: some View {
		ZStack {
			InstallProgressView(app: app, viewModel: viewModel)
			_status()
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
		.sheet(isPresented: $_isWebviewPresenting) {
			SafariRepresentableView(url: installer.pageEndpoint).ignoresSafeArea()
		}
		.onReceive(viewModel.$status) { newStatus in
			_manifestTimeout?.cancel()
			_manifestTimeout = nil
			
			if case .ready = newStatus {
				_manifestTimeout = InstallManifestTimeout.start(for: viewModel)
				if _serverMethod == 0 {
					UIApplication.shared.open(URL(string: installer.iTunesLink)!)
				} else if _serverMethod == 1 {
					_isWebviewPresenting = true
				}
			}
            
            if case .installing = newStatus {
                if progressTask == nil {
                    progressTask = startInstallProgressPolling(
                        bundleID: app.identifier!,
                        viewModel: viewModel
                    )
                }
            }
			
			if case .sendingPayload = newStatus, _serverMethod == 1 {
				_isWebviewPresenting = false
			}
            
            switch newStatus {
            case .completed, .broken(_):
                progressTask?.cancel()
                progressTask = nil
                BackgroundAudioManager.shared.stop()
            default:
                break
            }
			
			if case .completed = newStatus {
				_removeWorkDir()
			}
			
			if case .broken(let error) = newStatus, error is InstallManifestTimeoutError {
				_isWebviewPresenting = false
				// Give the web sheet time to close so the alert has somewhere to show
				DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
					UIAlertController.showAlertWithOk(
						title: .localized("Install"),
						message: error.localizedDescription,
						action: { dismiss() }
					)
				}
			}
		}
		.onAppear(perform: _install)
		.onAppear {
			BackgroundAudioManager.shared.start()
		}
		.onDisappear {
			_manifestTimeout?.cancel()
            progressTask?.cancel()
            progressTask = nil
			BackgroundAudioManager.shared.stop()
			if let token = _installToken {
				token.isDismissed = true
			}
			if _canRemoveWorkDirOnDisappear {
				_removeWorkDir()
			}
		}
	}
	
	// The local server goes away with this view, but an idevice upload keeps running after dismiss
	private var _canRemoveWorkDirOnDisappear: Bool {
		if _installationMethod == 0 {
			return true
		}
		
		switch viewModel.status {
		case .completed, .broken:
			return true
		default:
			return false
		}
	}
	
	private func _removeWorkDir() {
		guard let dir = _workDir else { return }
		_workDir = nil
		InstallWorkDirCleaner.remove(dir)
	}
	
	@ViewBuilder
	private func _status() -> some View {
		Label(viewModel.statusLabel, systemImage: viewModel.statusImage)
			.padding()
			.labelStyle(.titleAndIcon)
			.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
			.animation(.smooth, value: viewModel.statusImage)
	}
	
	private func _install() {
        guard isSharing || app.identifier != Bundle.main.bundleIdentifier! || _installationMethod == 1 else {
            UIAlertController.showAlertWithOk(
                title: .localized("Install"),
                message: .localized("You cannot update ‘%@‘ with itself, please use an alternative tool to update it.", arguments: Bundle.main.name)
            )
            return
        }
		
		// Made here while the view is installed, because the task can outlive it
		let token = _InstallSheetToken()
		_installToken = token

		Task.detached {
			do {
				let handler = await ArchiveHandler(app: app, viewModel: viewModel)
				try await handler.move()
				
				let packageUrl = try await handler.archive()
				let workDir = await handler.workDir
				
				if await !isSharing {
					await MainActor.run {
						_workDir = workDir
					}
					
                    if await _installationMethod == 0 {
                        // Fully Local needs its hostname to resolve to this device
                        if await _serverMethod == 0 {
                            try LocalHostCheck.verify()
                        }
                        let didStart = try await MainActor.run { () throws -> Bool in
                            // A dismissed sheet has taken its server with it, so there is nothing to start
                            guard !token.isDismissed else { return false }
                            try installer.start()
                            installer.packageUrl = packageUrl
                            viewModel.status = .ready
                            return true
                        }
                        if !didStart {
                            InstallWorkDirCleaner.remove(workDir)
                            return
                        }
                        
                        if case .installing = await viewModel.status {
                            let task = await startInstallProgressPolling(
                                bundleID: app.identifier!,
                                viewModel: viewModel
                            )

                            await MainActor.run {
                                progressTask = task
                            }
                        }
                    }
                    else if await _installationMethod == 1 {
                        let handler = await InstallationProxy(viewModel: viewModel)
                        try await handler.install(at: packageUrl, suspend: app.identifier == Bundle.main.bundleIdentifier!)
                    }
				} else {
					let package = try await handler.moveToArchive(packageUrl, shouldOpen: !_useShareSheet)
					// Only once the IPA is in Archives, so a failed move keeps the only copy
					if let package, FileManager.default.fileExists(atPath: package.path) {
						InstallWorkDirCleaner.remove(workDir)
					}
					
					if await !_useShareSheet {
						await MainActor.run {
							dismiss()
						}
					} else {
						if let package {
							await MainActor.run {
								dismiss()
								UIActivityViewController.show(activityItems: [package])
							}
						}
					}
				}
			} catch {
                await progressTask?.cancel()
				await MainActor.run {
					// Nothing serves or uploads the folder once an error lands here
					_removeWorkDir()
					UIAlertController.showAlertWithOk(
						title: .localized("Install"),
						message: error.localizedDescription,
						action: {
							HeartbeatManager.shared.start(true)
							dismiss()
						}
					)
				}
			}
		}
	}
    private func startInstallProgressPolling(
            bundleID: String,
            viewModel: InstallerStatusViewModel
        ) -> Task<Void, Never> {
            InstallProgressPoller.start(bundleID: bundleID, viewModel: viewModel)
        }
}

/// Lets the install task see that its sheet was dismissed. Only touched on the main thread.
private final class _InstallSheetToken {
	var isDismissed = false
}
