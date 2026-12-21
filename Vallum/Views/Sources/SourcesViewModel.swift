//
//  SourcesViewModel.swift
//  Feather
//
//  Created by samara on 30.04.2025.
//

import Foundation
import AltSourceKit
import SwiftUI
import NimbleJSON

// MARK: - Class
final class SourcesViewModel: ObservableObject {
	static let shared = SourcesViewModel()
	
	typealias RepositoryDataHandler = Result<ASRepository, Error>
	
	private let _dataService = NBFetchService()
	
	@Published var isFinished = true
	@Published var sources: [AltSource: ASRepository] = [:]
	// Bumped when a fetch ends, even if a queued fetch starts in the same turn
	@Published private(set) var loadGeneration = 0

	// The latest call that arrived during a fetch, run once that fetch ends
	private var _pendingFetch: (sources: FetchedResults<AltSource>, refresh: Bool)?

	@MainActor
	func fetchSources(_ sources: FetchedResults<AltSource>, refresh: Bool = false, batchSize: Int = 4) async {
		// isfinished is used to prevent multiple fetches at the same time
		guard isFinished else {
			let wantsRefresh = refresh || (_pendingFetch?.refresh ?? false)
			_pendingFetch = (sources: sources, refresh: wantsRefresh)
			return
		}
		
		let current = Array(sources)
		
		// Drop repos whose source was deleted
		let kept = self.sources.filter { current.contains($0.key) }
		if kept.count != self.sources.count {
			self.sources = kept
			// Lists drop a deleted source's apps now, not when the next fetch ends
			loadGeneration += 1
		}
		
		// Without refresh only fetch sources that have no repo yet, which also retries failed ones
		let targets = refresh ? current : current.filter { self.sources[$0] == nil }
		if targets.isEmpty { return }
		
		isFinished = false
		
		// Read Core Data values here on the main actor so child tasks never touch managed objects
		let requests = targets.map { (source: $0, url: $0.sourceURL) }
		let dataService = _dataService
		
		for startIndex in stride(from: 0, to: requests.count, by: batchSize) {
			let endIndex = min(startIndex + batchSize, requests.count)
			let batch = requests[startIndex..<endIndex]
			
			let batchResults = await withTaskGroup(of: (AltSource, ASRepository?).self, returning: [AltSource: ASRepository].self) { group in
				for request in batch {
					let source = request.source
					let url = request.url
					group.addTask {
						guard let url else {
							return (source, nil)
						}
						
						return await withCheckedContinuation { continuation in
							dataService.fetch(from: url) { (result: RepositoryDataHandler) in
								switch result {
								case .success(let repo):
									continuation.resume(returning: (source, repo))
								case .failure(_):
									continuation.resume(returning: (source, nil))
								}
							}
						}
					}
				}
				
				var results = [AltSource: ASRepository]()
				for await (source, repo) in group {
					if let repo {
						results[source] = repo
					}
				}
				return results
			}
			
			for request in batch {
				if let repo = batchResults[request.source] {
					self.sources[request.source] = repo
				} else if refresh {
					// A repo that now fails disappears after a refresh, like before
					self.sources[request.source] = nil
				}
			}
		}
		
		// Set in the same main actor turn as the last sources write so views see both together
		isFinished = true
		loadGeneration += 1

		if let pending = _pendingFetch {
			_pendingFetch = nil
			await fetchSources(pending.sources, refresh: pending.refresh, batchSize: batchSize)
		}
	}
}
