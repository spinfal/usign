//
//  ContainerMetadata.swift
//  Vallum
//

import Foundation

/// The identity iOS writes into every data container: the bundle ID or App Group it belongs to
public struct ContainerMetadata: Equatable {
	public static let fileName = ".com.apple.mobile_container_manager.metadata.plist"
	
	public let identifier: String
	public let containerURL: URL
	
	/// For an identity found another way, such as iOS's app database
	public init(identifier: String, containerURL: URL) {
		self.identifier = identifier
		self.containerURL = containerURL
	}
	
	public init?(containerURL: URL) {
		let url = containerURL.appendingPathComponent(Self.fileName)
		guard
			let data = try? Data(contentsOf: url),
			let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
			let identifier = plist["MCMMetadataIdentifier"] as? String,
			!identifier.isEmpty
		else {
			return nil
		}
		self.identifier = identifier
		self.containerURL = containerURL
	}
}
