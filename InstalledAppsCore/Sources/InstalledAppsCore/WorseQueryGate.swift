//
//  WorseQueryGate.swift
//  Vallum
//

import Foundation

/// Whether worse_query can still work on this device. Apple fixed it in iOS 27.3 beta 2
/// (build 24C5049d), and it needs an App Group in the app's signature.
public enum WorseQueryGate {
	/// The first build where worse_query no longer works
	static let firstPatchedBuild = "24C5049"

	public static func isEligible(majorVersion: Int, minorVersion: Int, patchVersion: Int, build: String, appGroups: [String]) -> Bool {
		guard !appGroups.isEmpty else { return false }
		switch majorVersion {
		case 26:
			// iOS 26.0 up to 26.7.3
			return (minorVersion, patchVersion) <= (7, 3)
		case 27:
			return Self.build(build, isBefore: firstPatchedBuild)
		default:
			return false
		}
	}

	/// True when build comes before reference. A build reads as a number, a train letter and a
	/// build number. Betas are numbered 5000 and up and come before the release builds of the
	/// same train, which are numbered below 1000. Unreadable builds count as not before.
	public static func build(_ build: String, isBefore reference: String) -> Bool {
		guard let lhs = _parse(build), let rhs = _parse(reference) else { return false }
		return lhs < rhs
	}

	private static func _parse(_ build: String) -> (Int, Character, Int, Int)? {
		var rest = Substring(build)
		let major = rest.prefix { $0.isASCII && $0.isNumber }
		rest = rest.dropFirst(major.count)
		guard let majorNumber = Int(major), let train = rest.first, train.isASCII, train.isUppercase else { return nil }
		rest = rest.dropFirst()
		let digits = rest.prefix { $0.isASCII && $0.isNumber }
		guard let number = Int(digits) else { return nil }
		// Betas sort before releases within a train
		let isRelease = number < 1000 ? 1 : 0
		return (majorNumber, train, isRelease, number)
	}
}
