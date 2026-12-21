//
//  ImageRow.swift
//  Ksign
//
//  Created by Nagata Asami on 25/7/25.
//

import SwiftUI
import ImageIO

struct ImageRow: View {
    let file: FileItem

    @Environment(\.displayScale) private var displayScale

    @State private var loadedImage: UIImage?
    @State private var loadedKey: String?
    @State private var isLoading = true

    var body: some View {
        Group {
            if let image = loadedImage {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .clipped()
            } else if isLoading {
                ProgressView()
                    .scaleEffect(0.6)
            } else {
                Image(systemName: "photo")
                    .foregroundColor(.accentColor)
                    .font(.title2)
            }
        }
        .frame(width: 32, height: 32)
        .background(Color(.systemGray6))
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .onAppear {
            loadImage()
        }
    }

    private func loadImage() {
        guard file.isImageFile else {
            isLoading = false
            return
        }

        let url = file.url
        let path = url.path

        // Show the last thumbnail for this path right away without touching the disk on main
        if loadedImage == nil, let entry = _ImageRowThumbnailCache.shared.object(forKey: path as NSString) {
            loadedImage = entry.image
            loadedKey = entry.key
            isLoading = false
        }

        let currentKey = loadedKey
        let pixelSize = 32 * displayScale

        DispatchQueue.global(qos: .userInitiated).async {
            let key = _ImageRowThumbnailCache.key(for: url, pixelSize: pixelSize)

            // Already showing the current contents of this file
            if currentKey == key {
                return
            }

            let image: UIImage?
            if let entry = _ImageRowThumbnailCache.shared.object(forKey: path as NSString), entry.key == key {
                image = entry.image
            } else {
                image = _ImageRowThumbnailCache.thumbnail(for: url, pixelSize: pixelSize)
                if let image = image {
                    _ImageRowThumbnailCache.shared.setObject(_ImageRowThumbnailEntry(image: image, key: key), forKey: path as NSString)
                }
            }

            DispatchQueue.main.async {
                self.loadedImage = image
                self.loadedKey = image == nil ? nil : key
                self.isLoading = false
            }
        }
    }
}

private final class _ImageRowThumbnailEntry {
    let image: UIImage
    let key: String

    init(image: UIImage, key: String) {
        self.image = image
        self.key = key
    }
}

// Kept outside the view so background queues can use it without main actor isolation
private enum _ImageRowThumbnailCache {
    // Keyed by path. The entry key carries the modification date so stale thumbnails get replaced.
    static let shared: NSCache<NSString, _ImageRowThumbnailEntry> = {
        let cache = NSCache<NSString, _ImageRowThumbnailEntry>()
        cache.countLimit = 400
        return cache
    }()

    // Fresh stat each time since URL resource values can be cached.
    // Size and file id catch a file deleted and extracted again with the same date.
    // Pixel size keeps thumbnails made for another display scale from being reused.
    static func key(for url: URL, pixelSize: CGFloat) -> String {
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let modified = (attrs?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? -1
        let fileID = (attrs?[.systemFileNumber] as? NSNumber)?.uint64Value ?? 0
        return "\(url.path)|\(modified)|\(size)|\(fileID)|\(Int(pixelSize))"
    }

    // Downsamples so the shorter side covers the square thumbnail at the given pixel size
    static func thumbnail(for url: URL, pixelSize: CGFloat) -> UIImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions) else {
            return nil
        }

        var maxPixelSize = pixelSize
        if let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let widthNumber = properties[kCGImagePropertyPixelWidth] as? NSNumber,
           let heightNumber = properties[kCGImagePropertyPixelHeight] as? NSNumber {
            let width = CGFloat(widthNumber.doubleValue)
            let height = CGFloat(heightNumber.doubleValue)
            let longSide = max(width, height)
            let shortSide = max(1, min(width, height))
            if longSide > 0 {
                maxPixelSize = min(longSide, ceil(pixelSize * longSide / shortSide))
            }
        }

        let thumbnailOptions = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ] as CFDictionary

        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions) else {
            return nil
        }
        return UIImage(cgImage: cgImage)
    }
}
