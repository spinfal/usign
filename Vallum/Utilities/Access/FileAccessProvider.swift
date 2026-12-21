//
//  FileAccessProvider.swift
//  Vallum
//

import Foundation
import InstalledAppsCore

/// One way of reaching other apps' data folders, such as pasted tokens or hotd0g
protocol FileAccessProvider: AnyObject {
	var method: AccessMethod { get }
	/// Gets access once for this launch and reports whether it works
	func prepare() async -> AccessState
	/// True when the path can be read with the access this provider holds
	func ensureAccess(to path: String) async -> Bool
	/// Gives up every grant this provider holds
	func shutDown()
}
