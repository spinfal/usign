//
//  AboutView.swift
//  Vallum
//

import SwiftUI
import NimbleViews

// MARK: - View
struct AboutView: View {
	@AppStorage("Vallum.patchNotesSeenVersion") private var _patchNotesSeenVersion: String = ""
	@State private var _isPatchNotesPresenting = false

	private let _credits: [CreditsModel] = [
		.init(name: "spin", desc: String.localized("Vallum developer"), github: "spinfal"),
		.init(name: "Nyasami", desc: String.localized("Ksign developer"), github: "Nyasami"),
		.init(name: "samara", desc: String.localized("Feather developer"), github: "claration"),
		.init(name: "Lakhan Lothiyi", desc: String.localized("AltStore repositories"), github: "llsc12"),
	]

	// MARK: Body
	var body: some View {
		NBList(.localized("About")) {
			Section {
				_header()
			}
			.frame(maxWidth: .infinity)
			.listRowBackground(EmptyView())

			NBSection(.localized("Credits")) {
				ForEach(_credits, id: \.self) { credit in
					_credit(credit)
				}
			}

			NBSection(.localized("Based On")) {
				_link(title: "Ksign", subtitle: "Nyasami", url: "https://github.com/nyasami/ksign")
				_link(title: "Feather", subtitle: "samara", url: "https://github.com/claration/Feather")
			} footer: {
				Text(.localized("Vallum is a fork of Ksign, which is based on Feather. Thanks to everyone who built and translated them."))
			}

			Section {
				EmptyView()
			} footer: {
				Text(Bundle.main.bundleIdentifier ?? "")
					.frame(maxWidth: .infinity)
			}
		}
		.sheet(isPresented: $_isPatchNotesPresenting) {
			VallumPatchNotesView()
		}
		.onAppear {
			// Show the patch notes once for each new version
			guard _patchNotesSeenVersion != Bundle.main.version else { return }
			_patchNotesSeenVersion = Bundle.main.version
			DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
				_isPatchNotesPresenting = true
			}
		}
	}
}

// MARK: - Extension: view
extension AboutView {
	@ViewBuilder
	private func _header() -> some View {
		Button {
			_isPatchNotesPresenting = true
		} label: {
			VStack(spacing: 6) {
				Image(uiImage: Self._currentIcon())
					.appIconStyle(size: 72)

				Text(verbatim: "Vallum")
					.font(.largeTitle)
					.bold()
					.foregroundStyle(.accent)

				HStack(spacing: 4) {
					Text(.localized("Version"))
					Text(Bundle.main.version)
					Text(.localized("Beta"))
				}
				.font(.footnote)
				.foregroundStyle(.secondary)

				Text(.localized("Show patch notes"))
					.bg()
					.font(.footnote)
					.foregroundStyle(.accent)
					.padding(.top, 4)
			}
			.frame(maxWidth: .infinity)
			.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
	}

	@ViewBuilder
	private func _credit(_ credit: CreditsModel) -> some View {
		FRIconCellView(
			title: credit.name ?? credit.github,
			subtitle: credit.desc ?? "",
			iconUrl: URL(string: "https://github.com/\(credit.github).png"),
			trailing: AnyView(
				Image(systemName: "arrow.up.right")
					.foregroundStyle(.secondary)
			)
		)
		.contentShape(Rectangle())
		.onTapGesture {
			if let url = URL(string: "https://github.com/\(credit.github)") {
				UIApplication.shared.open(url)
			}
		}
	}

	@ViewBuilder
	private func _link(title: String, subtitle: String, url: String) -> some View {
		Button {
			if let url = URL(string: url) {
				UIApplication.shared.open(url)
			}
		} label: {
			HStack {
				VStack(alignment: .leading, spacing: 2) {
					Text(verbatim: title)
						.foregroundStyle(.primary)
					Text(verbatim: subtitle)
						.font(.footnote)
						.foregroundStyle(.secondary)
				}
				Spacer()
				Image(systemName: "arrow.up.right")
					.foregroundStyle(.secondary)
			}
			.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
	}

	/// The icon the app shows on the Home Screen right now, including a chosen alternate icon
	private static func _currentIcon() -> UIImage {
		if
			let name = UIApplication.shared.alternateIconName,
			let image = UIImage(named: name)
		{
			return image
		}
		return UIImage(named: Bundle.main.iconFileName ?? "")
			?? UIImage(named: "App_Unknown")
			?? UIImage()
	}
}

// MARK: - Patch notes
struct VallumPatchNotesView: View {
	@Environment(\.dismiss) private var dismiss

	var body: some View {
		NBNavigationView(.localized("Patch Notes"), displayMode: .inline) {
			Form {
				ForEach(VallumPatchNotes.releases, id: \.version) { release in
					Section {
						ForEach(release.notes, id: \.self) { note in
							Text(.localized(note))
								.padding(.vertical, 2)
						}
					} header: {
						Text(verbatim: "Vallum \(release.version)")
					}
				}
			}
			.toolbar {
				ToolbarItem(placement: .confirmationAction) {
					Button(.localized("Done")) {
						dismiss()
					}
				}
			}
		}
	}
}

enum VallumPatchNotes {
	struct Release {
		let version: String
		let notes: [String]
	}

	/// Newest release first
	static let releases: [Release] = [
		.init(version: "1.0.0", notes: [
			"The first Vallum release. It's a beta based on Ksign 1.6.",
			"Support for iPhone Duo. On the inner display, Vallum fills the screen, shows a sidebar instead of the tab bar, and uses two columns in Settings and the Library.",
			"A new signing option, Force iPhone Duo Full Screen, makes the apps you sign fill the inner display too. It's off by default because apps that weren't made for large screens may look stretched or break.",
			"Fully Local installs. Vallum creates a certificate authority on your device. Once you install and trust it, apps install from a server running on the device itself.",
			"Installing, signing, loading sources, downloading and browsing files are all faster.",
			"Safer IPA and zip extraction. An archive can no longer write files outside the folder it's extracted to.",
			"A new name and icon.",
		]),
	]
}
