//
//  LocalCertificateAuthority.swift
//  usign
//
//  Makes the HTTPS certificate for the "Fully Local" install server on the device.
//  Replaces backloop.dev, which shut down in September 2026 (upstream Ksign issue #143).
//  Based on the approach in upstream Ksign PR #144 by R0GUEEE.
//
//  A fresh root CA signs one server certificate for 127.0.0.1, ::1 and localhost.
//  The CA's private key only ever lives in memory and is dropped as soon as that one
//  certificate is signed. So the root the user trusts can never sign anything else,
//  even if someone copies every file the app has.
//

import Foundation
import Crypto
import X509
import SwiftASN1

enum LocalCertificateAuthority {
	struct Pack {
		/// Server certificate, PEM
		var cert: String
		/// Server private key, PEM
		var key: String
		/// Root CA certificate, DER. This is the file the user installs and trusts.
		var caDER: Data
		/// Host the server certificate is issued for
		var commonName: String
	}

	/// Host used in install URLs. iOS rejects install manifests on a loopback address
	/// ("The manifest URL isn't external"), so this must be a public name whose DNS
	/// answer is 127.0.0.1. sslip.io answers with the IP written in the name.
	static let commonName = "127-0-0-1.sslip.io"
	
	/// Every name the server certificate covers. Spare public names let the host change
	/// later without the user trusting a new certificate.
	static let dnsNames = [
		commonName,
		"127.0.0.1.nip.io",
		"lvh.me",
		"local.spin.rip",
		"localhost",
	]

	/// Apple rejects TLS server certificates valid for longer than 825 days
	static let validityDays = 800

	static func generate() throws -> Pack {
		let now = Date()
		// Back date a little so a slightly wrong clock does not reject a brand new certificate
		let notBefore = now.addingTimeInterval(-60 * 60)
		let notAfter = now.addingTimeInterval(TimeInterval(validityDays) * 24 * 60 * 60)

		// Root CA. Its private key never leaves this function.
		let caKey = X509.Certificate.PrivateKey(P256.Signing.PrivateKey())
		let caName = try DistinguishedName {
			CommonName("uSign Local CA \(Self._shortID())")
			OrganizationName("uSign")
		}
		let caCertificate = try X509.Certificate(
			version: .v3,
			serialNumber: X509.Certificate.SerialNumber(),
			publicKey: caKey.publicKey,
			notValidBefore: notBefore,
			notValidAfter: notAfter,
			issuer: caName,
			subject: caName,
			signatureAlgorithm: .ecdsaWithSHA256,
			extensions: try X509.Certificate.Extensions {
				Critical(BasicConstraints.isCertificateAuthority(maxPathLength: 0))
				Critical(KeyUsage(keyCertSign: true, cRLSign: true))
				SubjectKeyIdentifier(hash: caKey.publicKey)
			},
			issuerPrivateKey: caKey
		)

		// Server certificate signed by the CA above
		let leafKey = X509.Certificate.PrivateKey(P256.Signing.PrivateKey())
		let leafCertificate = try X509.Certificate(
			version: .v3,
			serialNumber: X509.Certificate.SerialNumber(),
			publicKey: leafKey.publicKey,
			notValidBefore: notBefore,
			notValidAfter: notAfter,
			issuer: caName,
			subject: try DistinguishedName {
				CommonName(commonName)
				OrganizationName("uSign")
			},
			signatureAlgorithm: .ecdsaWithSHA256,
			extensions: try X509.Certificate.Extensions {
				Critical(BasicConstraints.notCertificateAuthority)
				Critical(KeyUsage(digitalSignature: true, keyEncipherment: true))
				try ExtendedKeyUsage([.serverAuth])
				SubjectAlternativeNames(dnsNames.map { GeneralName.dnsName($0) } + [
					.ipAddress(ASN1OctetString(contentBytes: [127, 0, 0, 1])),
					.ipAddress(ASN1OctetString(contentBytes: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1])),
				])
				SubjectKeyIdentifier(hash: leafKey.publicKey)
				AuthorityKeyIdentifier(keyIdentifier: SubjectKeyIdentifier(hash: caKey.publicKey).keyIdentifier)
			},
			issuerPrivateKey: caKey
		)

		return Pack(
			cert: try leafCertificate.serializeAsPEM().pemString,
			key: try leafKey.serializeAsPEM().pemString,
			caDER: Data(try caCertificate.serializeAsPEM().derBytes),
			commonName: commonName
		)
	}

	/// Expiry date of a PEM server certificate, or nil if it cannot be read
	static func expiry(ofPEMCertificateAt url: URL) -> Date? {
		guard
			let pem = try? String(contentsOf: url, encoding: .utf8),
			let certificate = try? X509.Certificate(pemEncoded: pem)
		else {
			return nil
		}
		return certificate.notValidAfter
	}

	/// Tells apart CAs from different regenerations in iOS Settings
	private static func _shortID() -> String {
		String(UUID().uuidString.prefix(8))
	}
}
