//
//  SandboxExtension.swift
//  Vallum
//

import Darwin

/// The private sandbox extension calls, looked up at runtime so nothing links against them
enum SandboxExtension {
	private typealias _Consume = @convention(c) (UnsafePointer<CChar>) -> Int64
	private typealias _Release = @convention(c) (Int64) -> Int32
	
	// RTLD_DEFAULT
	private static let _everywhere = UnsafeMutableRawPointer(bitPattern: -2)
	
	private static let _consume: _Consume? = dlsym(_everywhere, "sandbox_extension_consume")
		.map { unsafeBitCast($0, to: _Consume.self) }
	
	private static let _release: _Release? = dlsym(_everywhere, "sandbox_extension_release")
		.map { unsafeBitCast($0, to: _Release.self) }
	
	/// Returns a handle of 0 or more on success, and -1 when it fails or the call is missing
	static func consume(_ token: String) -> Int64 {
		guard let consume = _consume else { return -1 }
		return token.withCString { consume($0) }
	}
	
	static func release(_ handle: Int64) {
		_ = _release?(handle)
	}
}
