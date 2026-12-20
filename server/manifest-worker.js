// uSign install manifest service, deployed as a Cloudflare Worker at ipa.tools.spin.rip.
//
// iOS only accepts an install manifest over publicly trusted HTTPS from a host that is not
// a loopback address. This Worker returns that manifest so users never have to trust a
// certificate. The app itself is still downloaded from uSign on the device, because the
// manifest only ever points back at the device.
//
// GET /genPlist?bundleid=&name=&version=&fetchurl=
// Deploy your own copy and set its address in uSign under Settings, Installation, Server.

const DEVICE_HOST = /^(localhost|\[::1\]|127\.\d{1,3}\.\d{1,3}\.\d{1,3}|10\.\d{1,3}\.\d{1,3}\.\d{1,3}|192\.168\.\d{1,3}\.\d{1,3}|172\.(1[6-9]|2\d|3[01])\.\d{1,3}\.\d{1,3})$/;
const headers = { "cache-control": "no-store", "x-content-type-options": "nosniff" };

function xml(s) {
	return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;").replace(/'/g, "&apos;");
}

function bad(what) {
	return new Response("invalid " + what + "\n", { status: 400, headers: { ...headers, "content-type": "text/plain" } });
}

export default {
	async fetch(request) {
		const url = new URL(request.url);
		if (request.method !== "GET" && request.method !== "HEAD") return new Response("method not allowed\n", { status: 405, headers });
		if (url.pathname === "/") return new Response("uSign install manifest service\n", { headers: { ...headers, "content-type": "text/plain" } });
		if (url.pathname !== "/genPlist") return new Response("not found\n", { status: 404, headers });

		const p = url.searchParams;
		const bundleid = p.get("bundleid") || "";
		const name = p.get("name") || "";
		const version = p.get("version") || "";
		const fetchurl = p.get("fetchurl") || "";

		if (!/^[A-Za-z0-9.\-]{1,255}$/.test(bundleid)) return bad("bundleid");
		if (name.length < 1 || name.length > 256) return bad("name");
		if (!/^[\x20-\x7E]{1,64}$/.test(version)) return bad("version");
		let target;
		try { target = new URL(fetchurl); } catch { return bad("fetchurl"); }
		// Only links back to the device itself, so this cannot point anyone at an outside download
		if (!["http:", "https:"].includes(target.protocol) || !DEVICE_HOST.test(target.hostname)) return bad("fetchurl");

		const plist = '<?xml version="1.0" encoding="UTF-8"?>\n' +
			'<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n' +
			'<plist version="1.0"><dict><key>items</key><array><dict>' +
			'<key>assets</key><array><dict><key>kind</key><string>software-package</string>' +
			'<key>url</key><string>' + xml(target.href) + '</string></dict></array>' +
			'<key>metadata</key><dict>' +
			'<key>bundle-identifier</key><string>' + xml(bundleid) + '</string>' +
			'<key>bundle-version</key><string>' + xml(version) + '</string>' +
			'<key>kind</key><string>software</string>' +
			'<key>title</key><string>' + xml(name) + '</string>' +
			'</dict></dict></array></dict></plist>\n';
		return new Response(plist, { headers: { ...headers, "content-type": "application/xml; charset=utf-8" } });
	}
};
