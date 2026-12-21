//
//  CarrierFolderPicker.swift
//  Vallum
//

import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Picks a folder in place. hotd0g needs the real folder, so this never makes a copy,
/// unlike the file importer used elsewhere in Vallum.
struct CarrierFolderPicker: UIViewControllerRepresentable {
	let onPick: (URL) -> Void

	func makeCoordinator() -> Coordinator {
		Coordinator(onPick: onPick)
	}

	func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
		let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false)
		picker.delegate = context.coordinator
		return picker
	}

	func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

	final class Coordinator: NSObject, UIDocumentPickerDelegate {
		let onPick: (URL) -> Void

		init(onPick: @escaping (URL) -> Void) {
			self.onPick = onPick
		}

		func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
			if let url = urls.first {
				onPick(url)
			}
		}
	}
}
