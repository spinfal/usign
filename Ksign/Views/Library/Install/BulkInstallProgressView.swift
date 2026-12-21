//
//  BulkInstallProgressView.swift
//  Ksign
//
//  Created by Nagata Asami on 27/1/26.
//

import SwiftUI
import NimbleViews
import IDeviceSwift
import OSLog

struct BulkInstallProgressView: View {
    var app: AppInfoPresentable
    @StateObject var viewModel = InstallerStatusViewModel()
    
    @AppStorage("Feather.installationMethod") private var _installationMethod: Int = 0
    @AppStorage("Feather.serverMethod") private var _serverMethod: Int = 1
    @StateObject var installer: ServerInstaller
    @State private var _isWebviewPresenting = false
    @State private var progressTask: Task<Void, Never>?
    @State private var _manifestTimeout: Task<Void, Never>?
    // Set once archive() returns, so a running zip is never deleted
    @State private var _workDir: URL?
    
    init(app: AppInfoPresentable) {
        self.app = app
        let method = UserDefaults.standard.integer(forKey: "Feather.installationMethod")
        let viewModel = InstallerStatusViewModel(isIdevice: method == 1)
        self._viewModel = StateObject(wrappedValue: viewModel)
        self._installer = StateObject(wrappedValue: ServerInstaller(app: app, viewModel: viewModel))
    }
    
    var body: some View {
        VStack {
            InstallProgressView(app: app, viewModel: viewModel)
        }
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
            
            // A grid cell can disappear while its server is still serving, so this waits for a final status
            if let dir = _workDir, _canRemoveWorkDir(for: newStatus) {
                _workDir = nil
                InstallWorkDirCleaner.remove(dir)
            }
            
            if case .broken = newStatus {
                _isWebviewPresenting = false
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
        }
    }
    
    // A broken install with a live server keeps its folder, since iOS can still ask for the payload late
    private func _canRemoveWorkDir(for status: InstallerStatusViewModel.InstallerStatus) -> Bool {
        switch status {
        case .completed:
            return true
        case .broken:
            return !installer.isRunning
        default:
            return false
        }
    }
    
    private func _install() {
        Task.detached {
            do {
                let handler = await ArchiveHandler(app: app, viewModel: viewModel)
                try await handler.move()
                
                let packageUrl = try await handler.archive()
                let workDir = await handler.workDir
                await MainActor.run {
                    _workDir = workDir
                }
                
                if await _installationMethod == 0 {
                    // Fully Local needs its hostname to resolve to this device
                    if await _serverMethod == 0 {
                        do {
                            try LocalHostCheck.verify()
                        } catch {
                            await MainActor.run { viewModel.status = .broken(error) }
                            return
                        }
                    }
                    do {
                        try await MainActor.run {
                            try installer.start()
                            installer.packageUrl = packageUrl
                            viewModel.status = .ready
                        }
                    } catch {
                        await MainActor.run { viewModel.status = .broken(error) }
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
                } else if await _installationMethod == 1 {
                    let proxy = await InstallationProxy(viewModel: viewModel)
                    try await proxy.install(at: packageUrl, suspend: app.identifier == Bundle.main.bundleIdentifier!)
                }
                
            } catch {
                await MainActor.run {
                    HeartbeatManager.shared.start(true)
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
