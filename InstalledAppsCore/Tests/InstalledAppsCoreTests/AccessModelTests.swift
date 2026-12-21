//
//  AccessModelTests.swift
//  Vallum
//

import XCTest
@testable import InstalledAppsCore

final class AccessModelTests: XCTestCase {
	private func freshDefaults(_ name: String) -> UserDefaults {
		UserDefaults().removePersistentDomain(forName: name)
		return UserDefaults(suiteName: name)!
	}

	func test_everythingIsOffByDefault() {
		let prefs = AccessPreferences(defaults: freshDefaults(#function))
		XCTAssertTrue(AccessMethod.allCases.allSatisfy { !prefs.isEnabled($0) })
	}

	func test_enablingPersists() {
		let defaults = freshDefaults(#function)
		AccessPreferences(defaults: defaults).setEnabled(true, for: .hotd0g)
		XCTAssertTrue(AccessPreferences(defaults: defaults).isEnabled(.hotd0g))
		XCTAssertFalse(AccessPreferences(defaults: defaults).isEnabled(.tokens))
	}

	func test_orderIsTokensThenHotd0gThenWorseQuery() {
		XCTAssertEqual(orderedMethods(enabled: [.worseQuery, .hotd0g, .tokens], remembered: nil), [.tokens, .hotd0g, .worseQuery])
	}

	func test_rememberedMethodGoesFirst() {
		XCTAssertEqual(orderedMethods(enabled: [.tokens, .hotd0g], remembered: .hotd0g), [.hotd0g, .tokens])
	}

	func test_disabledMethodsAreSkippedEvenIfRemembered() {
		XCTAssertEqual(orderedMethods(enabled: [.tokens], remembered: .hotd0g), [.tokens])
	}

	func test_cacheIsKeyedByBuildAndSignature() {
		let cache = AccessChoiceCache(defaults: freshDefaults(#function))
		cache.remember(.hotd0g, build: "24C65", signature: "A")
		XCTAssertEqual(cache.remembered(build: "24C65", signature: "A"), .hotd0g)
		XCTAssertNil(cache.remembered(build: "24C69", signature: "A"))
		XCTAssertNil(cache.remembered(build: "24C65", signature: "B"))
	}
}
