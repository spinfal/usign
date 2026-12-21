//
//  FRIconCellView.swift
//  NimbleKit
//
//  Created by samara on 3.05.2025.
//

import SwiftUI
import Nuke
import NukeUI
import NimbleViews

// MARK: - View
struct FRIconCellView: View {
	var title: String
	var subtitle: String
	var iconUrl: URL?
	var trailing: AnyView?
	
	init(
		title: String,
		subtitle: String,
		iconUrl: URL?,
		trailing: AnyView? = nil
	) {
		self.title = title
		self.subtitle = subtitle
		self.iconUrl = iconUrl
		self.trailing = trailing
	}
	
	// MARK: Body
	var body: some View {
		HStack(spacing: 9) {
			if let iconURL = iconUrl {
				LazyImage(url: iconURL) { state in
					if let image = state.image {
						image.appIconStyle()
					} else {
						standardIcon
					}
				}
				// Resize to the 56pt display size so the memory cache holds small images
				.processors([.resize(width: 56)])
				.pipeline(.storingOriginalData)
			} else {
				standardIcon
			}
			
			NBTitleWithSubtitleView(
				title: title,
				subtitle: subtitle,
				linelimit: 0
			)
			
			if let trailing = trailing {
				Spacer()
				trailing
			}
		}
	}
	
	var standardIcon: some View {
		Image("App_Unknown")
			.appIconStyle()
	}
}

// MARK: - Pipeline for resized images
extension ImagePipeline {
	/// Shares the caches and loader of the shared pipeline but keeps the original data on disk.
	/// Unprocessed requests for the same URL, such as the detail icon or the screenshot preview,
	/// then still load from disk instead of downloading again.
	static let storingOriginalData: ImagePipeline = {
		var configuration = ImagePipeline.shared.configuration
		configuration.dataCachePolicy = .storeOriginalData
		return ImagePipeline(configuration: configuration)
	}()
}
