//
//  InstalledAppsSetupView.swift
//  Vallum
//

import SwiftUI
import NimbleViews
import InstalledAppsCore

// MARK: - View
/// Where the user opts in to the methods the Installed Apps tab uses to reach other apps' data
struct InstalledAppsSetupView: View {
	@ObservedObject private var _coordinator = FileAccessCoordinator.shared
	@State private var _pasted = ""
	@State private var _isPickingCarrier = false
	@State private var _carrierError: String?
	@AppStorage("Vallum.installedApps.appStoreIcons") private var _appStoreIcons = false

	var body: some View {
		NBList(.localized("Installed Apps")) {
			Section {
				EmptyView()
			} footer: {
				Text(.localized("The Installed Apps tab in the Library lists the apps on this device and can show, back up, restore and clear their data. To reach other apps' data, Vallum uses bugs in iOS that Apple has not fixed. Access stays on this device, and nothing runs until you turn a method on below."))
			}

			_tokensSection()
			_hotd0gSection()
			_worseQuerySection()

			NBSection(.localized("Icons")) {
				Toggle(.localized("Find Missing Icons on the App Store"), isOn: $_appStoreIcons)
			} footer: {
				Text(.localized("When iOS has no icon for an app, Vallum can look it up on the App Store. That sends the app's bundle ID to Apple, so it is off by default."))
			}
		}
		.task {
			// Does nothing unless a method is on, so opening this page never probes on its own
			await _coordinator.start()
		}
		.onChange(of: _appStoreIcons) { _ in
			AppIconProvider.forgetMisses()
		}
		.sheet(isPresented: $_isPickingCarrier) {
			CarrierFolderPicker { url in
				Task {
					do {
						try await _coordinator.hotd0g?.setCarrierFolder(url)
						_carrierError = nil
						await _coordinator.retry()
					} catch {
						_carrierError = error.localizedDescription
					}
				}
			}
		}
	}
}

// MARK: - Extension: sections
extension InstalledAppsSetupView {
	@ViewBuilder
	private func _tokensSection() -> some View {
		NBSection(.localized("blobswap Tokens")) {
			_methodToggle(.tokens, title: .localized("Use Pasted Tokens"))
			if _coordinator.isEnabled(.tokens) {
				TextField(.localized("Paste tokens from blobswap"), text: $_pasted, axis: .vertical)
					.lineLimit(2...6)
					.font(.footnote.monospaced())
				Button(.localized("Add Tokens")) {
					let text = _pasted
					_pasted = ""
					Task { await _coordinator.addTokens(text) }
				}
				.disabled(_pasted.isEmpty)
				ForEach(_coordinator.tokens, id: \.raw) { token in
					VStack(alignment: .leading, spacing: 2) {
						Text(verbatim: token.path)
							.font(.footnote)
						Text(_tokenStatusText(token))
							.font(.caption)
							.foregroundStyle(.secondary)
					}
					.swipeActions {
						Button(role: .destructive) {
							Task { await _coordinator.removeToken(token) }
						} label: {
							Label(.localized("Delete"), systemImage: "trash")
						}
					}
				}
			}
		} footer: {
			Text(.localized("blobswap is a separate app that can make access tokens when its signature matches its bundle ID. Paste them here if Vallum can't use hotd0g itself."))
		}
	}

	@ViewBuilder
	private func _hotd0gSection() -> some View {
		NBSection("hotd0g") {
			_methodToggle(.hotd0g, title: .localized("Use hotd0g"))
			if _coordinator.isEnabled(.hotd0g), _coordinator.hotd0g?.needsCarrierFolder == true {
				Button(.localized("Choose Carrier Folder")) {
					_isPickingCarrier = true
				}
			}
			if let carrierError = _carrierError {
				Text(carrierError)
					.font(.footnote)
					.foregroundStyle(.red)
			}
		} footer: {
			Text(.localized("hotd0g goes through the Siri Shortcuts service. If that service stops answering, it stays that way until you restart your device."))
		}
	}

	@ViewBuilder
	private func _worseQuerySection() -> some View {
		let reason = WorseQueryAccessProvider.unavailableReason()
		NBSection("worse_query") {
			if let reason {
				VStack(alignment: .leading, spacing: 2) {
					Text(.localized("Use worse_query"))
					Text(reason)
						.font(.caption)
						.foregroundStyle(.secondary)
				}
			} else {
				_methodToggle(.worseQuery, title: .localized("Use worse_query"))
			}
		} footer: {
			Text(.localized("worse_query works on iOS 26.0 to 26.7.3 and 27.0 to 27.3 beta 1, and needs an App Group in Vallum's signature."))
		}
	}

	@ViewBuilder
	private func _methodToggle(_ method: AccessMethod, title: String) -> some View {
		Toggle(isOn: Binding(
			get: { _coordinator.isEnabled(method) },
			set: { enabled in
				Task { await _coordinator.setEnabled(enabled, for: method) }
			}
		)) {
			VStack(alignment: .leading, spacing: 2) {
				Text(title)
				Text(_stateText(_coordinator.states[method] ?? .off))
					.font(.caption)
					.foregroundStyle(_coordinator.states[method] == .working ? Color.green : Color.secondary)
			}
		}
		.disabled(_coordinator.isProbing)
	}

	private func _stateText(_ state: AccessState) -> String {
		switch state {
		case .off: return .localized("Off")
		case .untested:
			if _coordinator.isProbing { return .localized("Checking...") }
			return _coordinator.activeMethod != nil ? .localized("Not needed, another method works") : .localized("Not tried yet")
		case .working: return .localized("Working")
		case .unavailable(let reason): return reason
		case .failed(let reason): return reason
		}
	}

	private func _tokenStatusText(_ token: SandboxToken) -> String {
		switch _coordinator.tokenStore.status(for: token) {
		case .untested: return .localized("Not tried yet")
		case .working: return .localized("Working")
		case .failed(let code): return .localized("Not working") + " (\(code))"
		}
	}
}
