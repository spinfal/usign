//
//  TokenTests.swift
//  Vallum
//

import XCTest
@testable import InstalledAppsCore

final class TokenTests: XCTestCase {
	private func freshDefaults(_ name: String) -> UserDefaults {
		UserDefaults().removePersistentDomain(forName: name)
		return UserDefaults(suiteName: name)!
	}

	func test_tokenPathIsLastField() {
		let token = SandboxToken(raw: "abc;00;0000000000000002;com.apple.app-sandbox.read-write;01;01000011;0000000000000001;/var/mobile/Containers/Data/Application")
		XCTAssertEqual(token?.path, "/private/var/mobile/Containers/Data/Application")
	}

	func test_tokenWithoutSemicolonIsRejected() {
		XCTAssertNil(SandboxToken(raw: "not a token"))
	}

	func test_coversChildPathsOnly() {
		let token = SandboxToken(raw: "a;b;/private/var/mobile/Containers")!
		XCTAssertTrue(token.covers("/private/var/mobile/Containers/Data/Application/X"))
		XCTAssertTrue(token.covers("/var/mobile/Containers"))
		XCTAssertFalse(token.covers("/private/var/mobile/ContainersOther"))
		XCTAssertFalse(token.covers("/private/var/mobile"))
	}

	func test_addSplitsLinesAndSkipsDuplicatesAndJunk() {
		let store = TokenStore(defaults: freshDefaults(#function))
		let added = store.add(pasted: "a;b;/private/var/mobile/Containers\n\njunk\na;b;/private/var/mobile/Containers\n")
		XCTAssertEqual(added.count, 1)
		XCTAssertEqual(store.tokens.count, 1)
	}

	func test_tokensPersist() {
		let defaults = freshDefaults(#function)
		TokenStore(defaults: defaults).add(pasted: "a;b;/private/var/mobile/Media")
		XCTAssertEqual(TokenStore(defaults: defaults).tokens.map(\.path), ["/private/var/mobile/Media"])
	}

	func test_statusAfterFailedConsume() {
		let store = TokenStore(defaults: freshDefaults(#function))
		let token = store.add(pasted: "a;b;/private/var/mobile/Media")[0]
		XCTAssertEqual(store.status(for: token), .untested)
		store.record(consumeResult: -1, for: token)
		XCTAssertEqual(store.status(for: token), .failed(code: -1))
		store.record(consumeResult: 7, for: token)
		XCTAssertEqual(store.status(for: token), .working)
	}
}
