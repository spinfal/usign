//
//  Decompression.swift
//  feather
//
//  Created by samara on 21.08.2024.
//  Copyright (c) 2024 Samara M (khcrysalis)
//

import Foundation
import SWCompression
import Compression

private func _decompressor(for fileExtension: String) -> ((Data) throws -> Data)? {
	switch fileExtension {
	case "xz": return _decompressXZ
	case "lzma": return { try LZMA.decompress(data: $0) }
	case "bz2": return { try BZip2.decompress(data: $0) }
	case "gz": return { try GzipArchive.unarchive(archive: $0) }
	default: return nil
	}
}

func decompressData(_ data: Data, fileExtension: String) throws -> Data {
	guard let decompressor = _decompressor(for: fileExtension) else {
		throw TweakHandlerError.unsupportedFileExtension(fileExtension)
	}
	return try decompressor(data)
}

// Extracts tar data into a new UUID named folder inside directory and returns that folder
func extractTar(_ tarData: Data, into directory: URL) throws -> URL {
	let fileManager = FileManager.default
	let tarContainer = try TarContainer.open(container: tarData)
	
	let extractionDirectory = directory.appendingPathComponent(UUID().uuidString)
	try fileManager.createDirectory(at: extractionDirectory, withIntermediateDirectories: true)
	
	for entry in tarContainer {
		let entryPath = try extractionDirectory.archiveDestination(for: entry.info.name)
		
		if entry.info.type == .directory {
			try fileManager.createDirectory(at: entryPath, withIntermediateDirectories: true)
		} else if entry.info.type == .regular, let entryData = entry.data {
			try entryData.write(to: entryPath)
		}
	}
	
	return extractionDirectory
}

func extractFile(at fileURL: inout URL) throws {
	let fileExtension = fileURL.pathExtension.lowercased()
	
	if _decompressor(for: fileExtension) != nil {
		let outputURL = fileURL.deletingPathExtension()
		try decompressData(Data(contentsOf: fileURL), fileExtension: fileExtension).write(to: outputURL)
		fileURL = outputURL
		return
	}
	
	if fileExtension == "tar" {
		let tarData = try Data(contentsOf: fileURL)
		fileURL = try extractTar(tarData, into: fileURL.deletingLastPathComponent())
		return
	}
	
	throw TweakHandlerError.unsupportedFileExtension(fileExtension)
}

// Native xz decoding is much faster than the pure Swift one, which stays as the fallback
private func _decompressXZ(_ data: Data) throws -> Data {
	if let output = _nativeXZDecode(data) {
		return output
	}
	return try XZArchive.unarchive(archive: data)
}

// Returns nil unless the whole input decoded cleanly as one stream
private func _nativeXZDecode(_ input: Data) -> Data? {
	let bufferSize = 1 << 20
	let stream = UnsafeMutablePointer<compression_stream>.allocate(capacity: 1)
	defer { stream.deallocate() }
	
	guard compression_stream_init(stream, COMPRESSION_STREAM_DECODE, COMPRESSION_LZMA) == COMPRESSION_STATUS_OK else {
		return nil
	}
	defer { compression_stream_destroy(stream) }
	
	let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
	defer { buffer.deallocate() }
	
	var output = Data()
	let finished: Bool = input.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> Bool in
		guard let base = raw.baseAddress, raw.count > 0 else {
			return false
		}
		
		stream.pointee.src_ptr = base.assumingMemoryBound(to: UInt8.self)
		stream.pointee.src_size = raw.count
		stream.pointee.dst_ptr = buffer
		stream.pointee.dst_size = bufferSize
		
		let flags = Int32(COMPRESSION_STREAM_FINALIZE.rawValue)
		var result: Bool?
		
		while result == nil {
			let sourceBefore = stream.pointee.src_size
			let status = compression_stream_process(stream, flags)
			let produced = bufferSize - stream.pointee.dst_size
			
			switch status {
			case COMPRESSION_STATUS_OK:
				// guard against a stream that stops making progress
				if produced == 0 && stream.pointee.src_size == sourceBefore {
					result = false
				} else {
					output.append(buffer, count: produced)
					stream.pointee.dst_ptr = buffer
					stream.pointee.dst_size = bufferSize
				}
			case COMPRESSION_STATUS_END:
				output.append(buffer, count: produced)
				result = stream.pointee.src_size == 0
			default:
				result = false
			}
		}
		
		return result ?? false
	}
	
	guard finished, !output.isEmpty else {
		return nil
	}
	return output
}
