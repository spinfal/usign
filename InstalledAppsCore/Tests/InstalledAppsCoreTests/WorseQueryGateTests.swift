//
//  WorseQueryGateTests.swift
//  Vallum
//

import XCTest
@testable import InstalledAppsCore

final class WorseQueryGateTests: XCTestCase {
	func test_ios26UpTo2673IsEligible() {
		XCTAssertTrue(WorseQueryGate.isEligible(majorVersion: 26, minorVersion: 7, patchVersion: 3, build: "23H500", appGroups: ["group.x"]))
		XCTAssertTrue(WorseQueryGate.isEligible(majorVersion: 26, minorVersion: 0, patchVersion: 0, build: "23A341", appGroups: ["group.x"]))
		XCTAssertFalse(WorseQueryGate.isEligible(majorVersion: 26, minorVersion: 7, patchVersion: 4, build: "23H600", appGroups: ["group.x"]))
		XCTAssertFalse(WorseQueryGate.isEligible(majorVersion: 26, minorVersion: 8, patchVersion: 0, build: "23I100", appGroups: ["group.x"]))
	}

	func test_ios27BeforeBeta2IsEligible() {
		XCTAssertTrue(WorseQueryGate.isEligible(majorVersion: 27, minorVersion: 2, patchVersion: 1, build: "24B156", appGroups: ["group.x"]))
		XCTAssertTrue(WorseQueryGate.isEligible(majorVersion: 27, minorVersion: 3, patchVersion: 0, build: "24C5037i", appGroups: ["group.x"]))
	}

	func test_ios27Beta2AndLaterIsNot() {
		XCTAssertFalse(WorseQueryGate.isEligible(majorVersion: 27, minorVersion: 3, patchVersion: 0, build: "24C5049d", appGroups: ["group.x"]))
		XCTAssertFalse(WorseQueryGate.isEligible(majorVersion: 27, minorVersion: 3, patchVersion: 0, build: "24C65", appGroups: ["group.x"]))
		XCTAssertFalse(WorseQueryGate.isEligible(majorVersion: 27, minorVersion: 3, patchVersion: 0, build: "24C69", appGroups: ["group.x"]))
		XCTAssertFalse(WorseQueryGate.isEligible(majorVersion: 27, minorVersion: 4, patchVersion: 0, build: "24D5010a", appGroups: ["group.x"]))
	}

	func test_otherMajorVersionsAreNot() {
		XCTAssertFalse(WorseQueryGate.isEligible(majorVersion: 25, minorVersion: 9, patchVersion: 0, build: "22Z100", appGroups: ["group.x"]))
		XCTAssertFalse(WorseQueryGate.isEligible(majorVersion: 28, minorVersion: 0, patchVersion: 0, build: "25A100", appGroups: ["group.x"]))
	}

	func test_noAppGroupIsNotEligible() {
		XCTAssertFalse(WorseQueryGate.isEligible(majorVersion: 26, minorVersion: 0, patchVersion: 0, build: "23A341", appGroups: []))
	}

	func test_buildComparison() {
		XCTAssertTrue(WorseQueryGate.build("24C5037i", isBefore: "24C5049"))
		XCTAssertFalse(WorseQueryGate.build("24C5049d", isBefore: "24C5049"))
		XCTAssertFalse(WorseQueryGate.build("24C65", isBefore: "24C5049"))
		XCTAssertTrue(WorseQueryGate.build("24B156", isBefore: "24C5049"))
		XCTAssertFalse(WorseQueryGate.build("not a build", isBefore: "24C5049"))
	}
}
