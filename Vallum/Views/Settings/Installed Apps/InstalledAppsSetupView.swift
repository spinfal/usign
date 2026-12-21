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
	
	private let _store = TokenStore(defaults: .standard)
	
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
