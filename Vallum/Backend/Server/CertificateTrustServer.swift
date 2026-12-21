//
//  CertificateTrustServer.swift
//  Vallum
//
//  iOS only installs a certificate profile that comes from Safari, Mail or AirDrop.
//  This serves the public local CA certificate on localhost for a few minutes so
//  Safari can download it. Only the public certificate is served, never a key.
//

import Foundation
import Vapor
import UIKit

final class CertificateTrustServer {
	static let shared = CertificateTrustServer()

	private static let _path = "Vallum-Local-CA.cer"
	/// Long enough to switch to Safari and allow the download
	private static let _lifetime: TimeInterval = 180

	private var _server: Application?
	private var _stopWork: DispatchWorkItem?

	/// Starts serving the CA and opens it in Safari
	func openInSafari() throws {
		let data = try Data(contentsOf: FR.localCertificateAuthorityURL)
		let port = Int.random(in: 4000...8000)

		stop()

		let app = Application(ServerInstaller.env)
		app.threadPool = .init(numberOfThreads: 1)
		app.http.server.configuration.address = .hostname("127.0.0.1", port: port)
		app.http.server.configuration.port = port
		app.get(.constant(Self._path)) { req -> Response in
			var headers = HTTPHeaders()
			headers.add(name: .contentType, value: "application/x-x509-ca-cert")
			headers.add(name: .contentDisposition, value: "attachment; filename=\"\(Self._path)\"")
			return Response(status: .ok, version: req.version, headers: headers, body: .init(data: data))
		}
		try app.server.start()
		_server = app

		// Keeps the app awake in the background while Safari fetches the file
		BackgroundAudioManager.shared.start()

		let stopWork = DispatchWorkItem { [weak self] in self?.stop() }
		_stopWork = stopWork
		DispatchQueue.main.asyncAfter(deadline: .now() + Self._lifetime, execute: stopWork)

		UIApplication.shared.open(URL(string: "http://127.0.0.1:\(port)/\(Self._path)")!)
	}

	func stop() {
		_stopWork?.cancel()
		_stopWork = nil
		guard let app = _server else { return }
		_server = nil
		app.server.shutdown()
		app.shutdown()
		BackgroundAudioManager.shared.stop()
	}
}
