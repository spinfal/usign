//
//  QuickLookPreview.swift
//  Ksign
//
//  Created by Nagata Asami on 11/10/25.
//

import SwiftUI
import QuickLook
import UIKit


struct QuickLookPreview: UIViewControllerRepresentable {
    let fileURL: URL

    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        var fileURL: URL
        init(fileURL: URL) {
            self.fileURL = fileURL
        }
        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
            fileURL as QLPreviewItem
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(fileURL: fileURL) }

    func makeUIViewController(context: Context) -> UINavigationController {
        let ql = QLPreviewController()
        ql.dataSource = context.coordinator
        let nav = UINavigationController(rootViewController: ql)
        // nav.modalPresentationStyle = .fullScreen
        return nav
    }

    func updateUIViewController(_ uiViewController: UINavigationController, context: Context) {
        // Reloading resets the preview, so only do it when the file actually changes
        guard context.coordinator.fileURL != fileURL else { return }
        context.coordinator.fileURL = fileURL
        if let ql = uiViewController.viewControllers.first as? QLPreviewController {
            ql.reloadData()
        }
    }
}
