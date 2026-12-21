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

/// Which methods the user has turned on. Everything starts off, so nothing runs until the user opts in.
public struct AccessPreferences {
	private let _defaults: UserDefaults
	
	public init(defaults: UserDefaults) {
		self._defaults = defaults
	}
	
	public func isEnabled(_ method: AccessMethod) -> Bool {
		_defaults.bool(forKey: Self._key(for: method))
	}
	
	public func setEnabled(_ enabled: Bool, for method: AccessMethod) {
		_defaults.set(enabled, forKey: Self._key(for: method))
	}
	
	private static func _key(for method: AccessMethod) -> String {
		"Vallum.installedApps.enabled.\(method.rawValue)"
	}
}

/// The method that worked last, for one iOS build and one Vallum signature.
/// A new build or a re-sign means trying the methods in order again.
public struct AccessChoiceCache {
	private let _defaults: UserDefaults
	private static let _key = "Vallum.installedApps.rememberedMethods"
	
	public init(defaults: UserDefaults) {
		self._defaults = defaults
	}
	
	public func remembered(build: String, signature: String) -> AccessMethod? {
		let saved = _defaults.dictionary(forKey: Self._key) as? [String: String]
		return saved?[Self._entry(build: build, signature: signature)].flatMap(AccessMethod.init(rawValue:))
	}
	
	public func remember(_ method: AccessMethod, build: String, signature: String) {
		var saved = (_defaults.dictionary(forKey: Self._key) as? [String: String]) ?? [:]
		saved[Self._entry(build: build, signature: signature)] = method.rawValue
		_defaults.set(saved, forKey: Self._key)
	}
	
	private static func _entry(build: String, signature: String) -> String {
		"\(build)|\(signature)"
	}
}

/// The enabled methods in the order to try them: pasted tokens, hotd0g, then worse_query,
/// with the one that worked last moved to the front
public func orderedMethods(enabled: Set<AccessMethod>, remembered: AccessMethod?) -> [AccessMethod] {
	let inOrder = AccessMethod.allCases.filter { enabled.contains($0) }
	guard let remembered, enabled.contains(remembered) else { return inOrder }
	return [remembered] + inOrder.filter { $0 != remembered }
}
