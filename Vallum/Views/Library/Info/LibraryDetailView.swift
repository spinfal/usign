//
//  LibraryDetailView.swift
//  Vallum
//
//  Detail column of the Library on wide screens (iPhone Duo inner display).
//  Shows the app's actions on top of its info.
//

import SwiftUI
import NimbleViews

// MARK: - View
struct LibraryDetailView: View {
	var app: AppInfoPresentable
	@Binding var selectedSigningAppPresenting: AnyApp?
	@Binding var selectedInstallAppPresenting: AnyApp?
	@Binding var selectedAppDylibsPresenting: AnyApp?
	var onDelete: () -> Void

	// MARK: Body
	var body: some View {
		LibraryInfoContent(app: app) {
			Section {
				_primaryActions()

				Button(.localized("Show Dylibs"), systemImage: "puzzlepiece.extension") {
					selectedAppDylibsPresenting = AnyApp(base: app)
				}

				Button(.localized("Delete"), systemImage: "trash", role: .destructive) {
					onDelete()
				}
			}
		}
		.navigationTitle(app.name ?? .localized("Unknown"))
		.navigationBarTitleDisplayMode(.inline)
	}
}

// MARK: - Extension: View
extension LibraryDetailView {
	@ViewBuilder
	private func _primaryActions() -> some View {
		if app.isSigned {
			Button(.localized("Install"), systemImage: "square.and.arrow.down") {
				selectedInstallAppPresenting = AnyApp(base: app)
			}

			if let id = app.identifier {
				Button(.localized("Open"), systemImage: "app.badge.checkmark") {
					UIApplication.openApp(with: id)
				}
			}

			Button(.localized("Re-sign"), systemImage: "signature") {
				selectedSigningAppPresenting = AnyApp(base: app)
			}
		} else {
			Button(.localized("Sign & Install"), systemImage: "square.and.arrow.down.on.square") {
				selectedSigningAppPresenting = AnyApp(base: app, signAndInstall: true)
			}

			Button(.localized("Sign"), systemImage: "signature") {
				selectedSigningAppPresenting = AnyApp(base: app)
			}
		}

		Button(.localized("Export"), systemImage: "square.and.arrow.up") {
			selectedInstallAppPresenting = AnyApp(base: app, archive: true)
		}
	}
}
