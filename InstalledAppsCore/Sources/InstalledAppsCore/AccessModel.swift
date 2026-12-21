//
//  AccessModel.swift
//  Vallum
//

import Foundation

/// The ways Vallum can reach other apps' data folders
public enum AccessMethod: String, Codable, CaseIterable {
	case tokens
	case hotd0g
	case worseQuery
}

public enum AccessState: Equatable {
	case off
	case untested
	case working
	case unavailable(reason: String)
	case failed(reason: String)
}
