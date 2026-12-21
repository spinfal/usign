//
//  LocalHostCheck.swift
//  Vallum
//
//  Fully Local installs depend on a public name that resolves to 127.0.0.1.
//  DNS filters with rebinding protection (Control D "Block private IPs",
//  NextDNS, Pi-hole, many routers) rewrite that answer, and iOS then waits
//  forever at Ready. This catches it before the install starts.
//

import Foundation

enum LocalHostCheckError: LocalizedError {
	case notLoopback(host: String, address: String)
	case unresolved(host: String)

	var errorDescription: String? {
		switch self {
		case let .notLoopback(host, address):
			return .localized("Your DNS returns \(address) for \(host) instead of 127.0.0.1, so iOS can't reach Vallum. This usually happens when a DNS filter blocks private addresses (DNS rebinding protection). Allow \(host) in your filter, or switch to Semi Local or the idevice installation method.")
		case let .unresolved(host):
			return .localized("Vallum couldn't look up \(host), so iOS can't reach it. Check your connection and DNS filter, or switch to Semi Local or the idevice installation method.")
		}
	}
}

enum LocalHostCheck {
	/// Throws unless every IPv4 answer for the Fully Local host is a loopback address
	static func verify(host: String = ServerInstaller.sni) throws {
		var hints = addrinfo(ai_flags: 0, ai_family: AF_INET, ai_socktype: SOCK_STREAM, ai_protocol: 0, ai_addrlen: 0, ai_canonname: nil, ai_addr: nil, ai_next: nil)
		var result: UnsafeMutablePointer<addrinfo>?
		guard getaddrinfo(host, nil, &hints, &result) == 0, let first = result else {
			throw LocalHostCheckError.unresolved(host: host)
		}
		defer { freeaddrinfo(result) }

		var node: UnsafeMutablePointer<addrinfo>? = first
		while let info = node {
			if let address = info.pointee.ai_addr, address.pointee.sa_family == sa_family_t(AF_INET) {
				let ipv4 = address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
				// 127.0.0.0/8 in network byte order starts with 127
				if UInt32(bigEndian: ipv4.s_addr) >> 24 != 127 {
					var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
					var copy = ipv4
					inet_ntop(AF_INET, &copy, &buffer, socklen_t(INET_ADDRSTRLEN))
					throw LocalHostCheckError.notLoopback(host: host, address: String(cString: buffer))
				}
			}
			node = info.pointee.ai_next
		}
	}
}
