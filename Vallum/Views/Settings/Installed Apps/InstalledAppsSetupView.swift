//
//  InstalledAppsSetupView.swift
//  Vallum
//

import SwiftUI
import NimbleViews
import InstalledAppsCore

// MARK: - View
/// Temporary setup page for checking token access on a device. Task 4 replaces it with the full opt-in page.
struct InstalledAppsSetupView: View {
	@State private var _pasted = ""
	@State private var _result = ""
	@State private var _isTesting = false
	
	@State private var _hotd0gResult = ""
	@State private var _needsCarrier = false
	@State private var _isPickingCarrier = false
	
	private let _store = TokenStore(defaults: .standard)
	private static let _hotd0g = Hotd0gAccessProvider()
	
	var body: some View {
		NBList(.localized("Installed Apps")) {
			NBSection(.localized("Tokens")) {
				TextField(.localized("Paste tokens"), text: $_pasted, axis: .vertical)
					.lineLimit(3...8)
					.font(.footnote.monospaced())
				Button(.localized("Add Tokens")) {
					_store.add(pasted: _pasted)
					_pasted = ""
				}
				ForEach(_store.tokens, id: \.raw) { token in
					Text(token.path)
						.font(.footnote)
				}
			}
			
			NBSection("hotd0g") {
				Button(.localized("Test hotd0g")) {
					_testHotd0g()
				}
				.disabled(_isTesting)
				if _needsCarrier {
					Button(.localized("Choose Carrier Folder")) {
						_isPickingCarrier = true
					}
				}
				if !_hotd0gResult.isEmpty {
					Text(_hotd0gResult)
						.font(.footnote.monospaced())
						.textSelection(.enabled)
				}
			}
			
			NBSection(.localized("Test")) {
				Button(_isTesting ? String.localized("Testing...") : String.localized("Test Access")) {
					_test()
				}
				.disabled(_isTesting)
				if !_result.isEmpty {
					Text(_result)
						.font(.footnote.monospaced())
						.textSelection(.enabled)
				}
			}
		}
		.sheet(isPresented: $_isPickingCarrier) {
			CarrierFolderPicker { url in
				do {
					try Self._hotd0g.setCarrierFolder(url)
					_hotd0gResult = "carrier set: \(url.lastPathComponent)"
				} catch {
					_hotd0gResult = error.localizedDescription
				}
				_needsCarrier = Self._hotd0g.needsCarrierFolder
			}
		}
	}
	
	private func _testHotd0g() {
		_isTesting = true
		Task {
			let provider = Self._hotd0g
			let state = await provider.prepare()
			_needsCarrier = provider.needsCarrierFolder
			var lines = ["state: \(state)", "status: \(wq_hotdog_status())"]
			let identity = wq_hotdog_identity_problem()
			if !identity.isEmpty {
				lines.append("identity: \(identity)")
			}
			let root = Hotd0gAccessProvider.dataRoot
			if let folders = try? FileManager.default.contentsOfDirectory(atPath: root) {
				lines.append("\(root): \(folders.count) folders")
			}
			_hotd0gResult = lines.joined(separator: "\n")
			_isTesting = false
		}
	}
	
	private func _test() {
		_isTesting = true
		Task {
			let provider = TokenAccessProvider(store: _store)
			let state = await provider.prepare()
			var lines = ["state: \(state)"]
			for token in _store.tokens {
				lines.append("\(token.path): \(_store.status(for: token))")
			}
			let root = "/private/var/mobile/Containers/Data/Application"
			do {
				let folders = try FileManager.default.contentsOfDirectory(atPath: root)
				lines.append("\(root): \(folders.count) folders")
			} catch {
				lines.append("\(root): \(error.localizedDescription)")
			}
			_result = lines.joined(separator: "\n")
			_isTesting = false
		}
	}
}
