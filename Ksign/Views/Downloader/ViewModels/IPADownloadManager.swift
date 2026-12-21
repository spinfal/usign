//
//  IPADownloadManager.swift
//  Ksign
//
//  Created by Nagata Asami on 5/24/25.
//

import SwiftUI
import WebKit

class IPADownloadManager: NSObject, ObservableObject {
    @Published var downloadItems: [DownloadItem] = []
    
    var activeItems: [DownloadItem] {
        downloadItems.filter { !$0.isFinished }
    }
    
    var finishedItems: [DownloadItem] {
        downloadItems.filter { $0.isFinished }
    }
    
    private var urlSession: URLSession!
    private var activeDownloads: [Int: UUID] = [:] // taskIdentifier -> downloadItem.id
    // Last published progress per task, only touched on the serial URLSession delegate queue
    private var progressThrottle: [Int: (percent: Int, time: TimeInterval)] = [:]
    
    override init() {
        super.init()
        setupURLSession()
        loadDownloadedIPAs()
    }
    
    private func setupURLSession() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 300 // 5 minutes
        config.waitsForConnectivity = true
        urlSession = URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }

    func isIPAFile(_ url: URL) -> Bool {
        return url.pathExtension.lowercased() == "ipa"
    }

    func loadDownloadedIPAs() {
        let fileManager = FileManager.default
        
        let downloadDirectory = URL.documentsDirectory.appendingPathComponent("Downloads")
        
        
        let activeDownloads = downloadItems.filter { !$0.isFinished }

        // Reuse ids of files already listed so SwiftUI keeps their rows
        var existingIds: [String: UUID] = [:]
        for item in downloadItems where item.isFinished {
            if existingIds[item.localPath.path] == nil {
                existingIds[item.localPath.path] = item.id
            }
        }

        // Build the list locally and publish it once
        var newItems = activeDownloads

        do {
            try fileManager.createDirectoryIfNeeded(at: downloadDirectory)

            let fileURLs = try fileManager.contentsOfDirectory(at: downloadDirectory, includingPropertiesForKeys: [.fileSizeKey], options: [])

            for fileURL in fileURLs {
                if isIPAFile(fileURL) {
                    if activeDownloads.contains(where: { $0.localPath == fileURL }) {
                        continue
                    }

                    let fileSize = try fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize.map { Int64($0) } ?? 0

                    let item = DownloadItem(
                        id: existingIds[fileURL.path] ?? UUID(),
                        title: fileURL.lastPathComponent,
                        url: fileURL,
                        localPath: fileURL,
                        isFinished: true,
                        progress: 1.0,
                        totalBytes: fileSize,
                        bytesDownloaded: fileSize
                    )
                    newItems.append(item)
                }
            }

        } catch {
            print("Failed to load downloaded IPAs: \(error)")
        }

        downloadItems = newItems
    }
    
    func startDownload(url: URL, filename: String) {
        let fileManager = FileManager.default
        let downloadDirectory = URL.documentsDirectory.appendingPathComponent("Downloads")
        try? fileManager.createDirectoryIfNeeded(at: downloadDirectory)
        
        let destinationURL = downloadDirectory.appendingPathComponent(filename)
        let item = DownloadItem(
            title: filename,
            url: url,
            localPath: destinationURL,
            isFinished: false,
            progress: 0,
            totalBytes: 0,
            bytesDownloaded: 0
        )
        
        DispatchQueue.main.async {
            self.downloadItems.insert(item, at: 0)
        }
        
        let task = urlSession.downloadTask(with: url)
        
        activeDownloads[task.taskIdentifier] = item.id
        
        task.resume()
    }
    
    
    func cancelDownload(_ item: DownloadItem) {
        urlSession.getAllTasks { tasks in
            if let task = tasks.first(where: { task in
                self.activeDownloads[task.taskIdentifier] == item.id
            }) {
                task.cancel()
            }
        }
    }
    
    func handleITMSServicesURL(_ url: URL, completion: @escaping (Result<String, Error>) -> Void) {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let queryItems = components.queryItems,
              let manifestURLString = queryItems.first(where: { $0.name == "url" })?.value,
              let manifestURL = URL(string: manifestURLString) else {
            completion(.failure(NSError(domain: "ITMSError", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid manifest URL"])))
            return
        }
        
        urlSession.dataTask(with: manifestURL) { [weak self] data, _, error in
            guard let self = self else { return }
            if let error = error { completion(.failure(error)); return }
            guard let data = data else { completion(.failure(NSError(domain: "ITMSError", code: 2, userInfo: [NSLocalizedDescriptionKey: "No data"]))); return }
            
            self.parseManifestPlist(data) { result in
                switch result {
                case .success(let url):
                    let filename = url.lastPathComponent.isEmpty ? "app.ipa" : url.lastPathComponent
                    self.startDownload(url: url, filename: filename)
                    completion(.success(filename))
                case .failure(let error):
                    completion(.failure(error))
                }
            }
        }.resume()
    }

    func checkFileTypeAndDownload(url: URL, completion: @escaping (Result<String, Error>) -> Void) {
        if isIPAFile(url) {
            startDownload(url: url, filename: url.lastPathComponent)
            completion(.success(url.lastPathComponent))
        } else {
            completion(.failure(NSError(domain: "FileTypeError", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid file type"])))
        }
    }
    
    private func parseManifestPlist(_ data: Data, completion: @escaping (Result<URL, Error>) -> Void) {
        do {
            if let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
               let items = plist["items"] as? [[String: Any]],
               let firstItem = items.first,
               let assets = firstItem["assets"] as? [[String: Any]] {
                
                for asset in assets {
                    if let kind = asset["kind"] as? String, kind == "software-package",
                       let urlString = asset["url"] as? String,
                       let url = URL(string: urlString) {
                        completion(.success(url))
                        return
                    }
                }
            }
            completion(.failure(NSError(domain: "ManifestParseError", code: 2, userInfo: [NSLocalizedDescriptionKey: "No IPA URL found"])))
        } catch {
            completion(.failure(error))
        }
    }
}

    // MARK: - URLSessionDownloadDelegate

extension IPADownloadManager: URLSessionDownloadDelegate {
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let fileManager = FileManager.default
        guard let downloadItemId = activeDownloads[downloadTask.taskIdentifier],
              let localPath = downloadItems.first(where: { $0.id == downloadItemId })?.localPath else { return }

        do {
            if fileManager.fileExists(atPath: localPath.path) {
                try fileManager.removeItem(at: localPath)
            }
            try fileManager.moveItem(at: location, to: localPath)

            // Resolve the row by id on main because the array may have shifted
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }

                if let index = self.downloadItems.firstIndex(where: { $0.id == downloadItemId }) {
                    var updatedItem = self.downloadItems[index]
                    updatedItem.isFinished = true
                    updatedItem.progress = 1.0
                    if let fileSize = try? FileManager.default.attributesOfItem(atPath: localPath.path)[.size] as? Int64 {
                        updatedItem.totalBytes = fileSize
                        updatedItem.bytesDownloaded = fileSize
                    }
                    self.downloadItems[index] = updatedItem
                }
                self.activeDownloads.removeValue(forKey: downloadTask.taskIdentifier)
            }
        } catch {
            print("Error saving downloaded file: \(error)")
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                if let index = self.downloadItems.firstIndex(where: { $0.id == downloadItemId }) {
                    self.downloadItems.remove(at: index)
                }
                self.activeDownloads.removeValue(forKey: downloadTask.taskIdentifier)
            }
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        let taskId = downloadTask.taskIdentifier
        guard let downloadItemId = activeDownloads[taskId] else { return }

        let progress = totalBytesExpectedToWrite > 0 ? Double(totalBytesWritten) / Double(totalBytesExpectedToWrite) : 0
        let percent = Int(progress * 100)
        let now = ProcessInfo.processInfo.systemUptime

        // Publish on a whole percent change, every 100 ms, or on the final chunk
        if let last = progressThrottle[taskId],
           last.percent == percent,
           now - last.time < 0.1,
           totalBytesWritten != totalBytesExpectedToWrite {
            return
        }
        progressThrottle[taskId] = (percent: percent, time: now)

        DispatchQueue.main.async { [weak self] in
            guard let self = self,
                  let index = self.downloadItems.firstIndex(where: { $0.id == downloadItemId }) else { return }
            var item = self.downloadItems[index]
            guard item.progress != progress
                    || item.bytesDownloaded != totalBytesWritten
                    || item.totalBytes != totalBytesExpectedToWrite
            else {
                return
            }
            item.progress = progress
            item.bytesDownloaded = totalBytesWritten
            item.totalBytes = totalBytesExpectedToWrite
            self.downloadItems[index] = item
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        progressThrottle.removeValue(forKey: task.taskIdentifier)
        if error != nil {
            guard let downloadItemId = activeDownloads[task.taskIdentifier] else { return }

            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                if let index = self.downloadItems.firstIndex(where: { $0.id == downloadItemId }) {
                    self.downloadItems.remove(at: index)
                }
                self.activeDownloads.removeValue(forKey: task.taskIdentifier)
            }
        }
        activeDownloads.removeValue(forKey: task.taskIdentifier)
    }
}
