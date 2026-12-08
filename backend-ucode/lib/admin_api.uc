/**
 * Admin REST API handler for RoseNet Captive Portal on OpenWrt 24.10+ (ucode).
 *
 * Compatible with both uhttpd-mod-ucode (via handleUhttpd) and plain CGI (via handleCGI).
 * Maintains 100% JSON/status/cookie parity with legacy backend/main.go (/admin/*).
 */

import * as fs from 'fs';

const libDir = fs.dirname(sourcepath(0));
unshift(REQUIRE_SEARCH_PATH, libDir + '/*.uc');
const store = require('store');

let digestMod = null;
try {
	digestMod = require('digest');
} catch (e) {
	digestMod = null;
}

let zlibMod = null;
try {
	zlibMod = require('zlib');
} catch (e) {
	zlibMod = null;
}

const SESSION_COOKIE = 'voucher-admin-session';
const SESSION_TTL = 600;
const MAX_BODY_BYTES = 65536;

const WDAYS = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

const MIME_TYPES = {
	html: 'text/html; charset=utf-8',
	htm: 'text/html; charset=utf-8',
	js: 'application/javascript; charset=utf-8',
	mjs: 'application/javascript; charset=utf-8',
	css: 'text/css; charset=utf-8',
	json: 'application/json; charset=utf-8',
	svg: 'image/svg+xml',
	png: 'image/png',
	jpg: 'image/jpeg',
	jpeg: 'image/jpeg',
	gif: 'image/gif',
	ico: 'image/x-icon',
	woff: 'font/woff',
	woff2: 'font/woff2',
	txt: 'text/plain; charset=utf-8',
};

const HTTP_STATUS_TEXT = {
	'200': 'OK',
	'302': 'Found',
	'400': 'Bad Request',
	'401': 'Unauthorized',
	'403': 'Forbidden',
	'404': 'Not Found',
	'405': 'Method Not Allowed',
	'413': 'Payload Too Large',
	'500': 'Internal Server Error',
};

function ensureDir(dir, mode) {
	if (!dir || dir == '.' || dir == '/' || fs.stat(dir))
		return true;
	let parent = fs.dirname(dir);
	if (parent && parent != dir)
		ensureDir(parent, mode);
	return fs.mkdir(dir, mode ?? 0755) || !!fs.stat(dir);
}

function getSessionDir() {
	let envDir = getenv('ROSENET_SESSION_DIR');
	if (envDir && length(envDir) > 0)
		return envDir;
	if (fs.stat('/tmp'))
		return '/tmp/rosenet_sessions';
	return store.getDataDir() + '/.rosenet_sessions';
}

function getWebRoot() {
	let envRoot = getenv('ROSENET_WEB_ROOT');
	if (envRoot && length(envRoot) > 0)
		return envRoot;
	if (fs.stat('/www/voucher'))
		return '/www/voucher';
	return 'frontend';
}

function randomHex(numBytes) {
	let fp = fs.open('/dev/urandom', 'r');
	if (fp) {
		let bytes = fp.read(numBytes);
		fp.close();
		if (bytes && length(bytes) == numBytes)
			return hexenc(bytes);
	}
	let out = '';
	while (length(out) < numBytes * 2) {
		let c = clock(true);
		out += sprintf('%08x', (c ? (c[0] ^ c[1]) : time()) & 0xffffffff);
	}
	return substr(out, 0, numBytes * 2);
}

function constTimeEq(a, b) {
	if (type(a) != 'string' || type(b) != 'string')
		return false;
	let la = length(a);
	let lb = length(b);
	let diff = la ^ lb;
	let n = la < lb ? la : lb;
	for (let i = 0; i < n; i++)
		diff |= ord(a, i) ^ ord(b, i);
	return diff == 0;
}

function sha256Hex(str) {
	if (digestMod && type(digestMod.sha256) == 'function')
		return digestMod.sha256(str);

	// Fallback for minimal images without ucode-mod-digest: write via 0600 temp file so secrets never enter argv.
	let tmpDir = fs.stat('/tmp') ? '/tmp' : store.getDataDir();
	let tmp = sprintf('%s/.rn_hash_%s', tmpDir, randomHex(6));
	let fp = fs.open(tmp, 'w', 0600);
	if (!fp)
		return null;
	fp.write(str);
	fp.close();

	let p = fs.popen('sha256sum ' + tmp, 'r');
	let line = p ? p.read('line') : null;
	if (p)
		p.close();
	fs.unlink(tmp);

	let m = line ? match(line, /^([0-9a-fA-F]{64})/) : null;
	return m ? lc(m[1]) : null;
}

function hashPassword(plain) {
	let salt = randomHex(8);
	let h = sha256Hex(salt + ':' + plain);
	if (h)
		return sprintf('sha256:%s:%s', salt, h);
	return plain;
}

function verifyPassword(candidate, stored) {
	if (type(candidate) != 'string' || type(stored) != 'string')
		return false;
	if (substr(stored, 0, 7) == 'sha256:') {
		let rest = substr(stored, 7);
		let parts = split(rest, ':', 2);
		if (length(parts) == 2) {
			let h = sha256Hex(parts[0] + ':' + candidate);
			return h != null && constTimeEq(h, lc(parts[1]));
		}
		let h = sha256Hex(candidate);
		return h != null && constTimeEq(h, lc(rest));
	}
	return constTimeEq(candidate, stored);
}

function formatCookieDate(epoch) {
	let t = gmtime(epoch);
	return sprintf('%s, %02d %s %04d %02d:%02d:%02d GMT',
		WDAYS[t.wday] ?? 'Thu',
		t.mday,
		MONTHS[(t.mon - 1)] ?? 'Jan',
		t.year,
		t.hour,
		t.min,
		t.sec);
}

function pruneExpiredSessions(dir, now) {
	let d = fs.opendir(dir);
	if (!d)
		return;
	let name;
	while ((name = d.read()) != null) {
		if (!match(name, /^[0-9a-f]{32}$/))
			continue;
		let path = dir + '/' + name;
		let raw = fs.readfile(path);
		let expired = true;
		if (raw != null) {
			try {
				let obj = json(raw);
				if (type(obj) == 'object' && int(obj.expires_at ?? 0) > now)
					expired = false;
			} catch (e) {
				expired = true;
			}
		}
		if (expired)
			fs.unlink(path);
	}
	d.close();
}

function createSession() {
	let dir = getSessionDir();
	ensureDir(dir, 0700);
	let now = time();
	pruneExpiredSessions(dir, now);

	let token = randomHex(16);
	let path = dir + '/' + token;
	let fp = fs.open(path, 'w', 0600);
	if (!fp)
		die('Failed to write session file');
	fp.write(sprintf('%J\n', { created_at: now, expires_at: now + SESSION_TTL }));
	fp.close();
	return { token, expires_at: now + SESSION_TTL };
}

function extractSessionToken(cookieHeader) {
	if (type(cookieHeader) != 'string' || length(cookieHeader) == 0)
		return null;
	let parts = split(cookieHeader, ';');
	for (let part in parts) {
		let eq = index(part, '=');
		if (eq < 0)
			continue;
		let k = trim(substr(part, 0, eq));
		let v = trim(substr(part, eq + 1));
		if (k == SESSION_COOKIE && match(v, /^[0-9a-f]{32}$/))
			return v;
	}
	return null;
}

function isAuthorized(req) {
	let token = extractSessionToken(req.headers.cookie);
	if (!token)
		return false;

	let path = getSessionDir() + '/' + token;
	let raw = fs.readfile(path);
	if (raw == null)
		return false;

	try {
		let obj = json(raw);
		if (type(obj) == 'object' && int(obj.expires_at ?? 0) > time())
			return true;
	} catch (e) {
		// Fall through and unlink corrupt/expired session.
	}
	fs.unlink(path);
	return false;
}

function deleteSession(req) {
	let token = extractSessionToken(req.headers.cookie);
	if (token)
		fs.unlink(getSessionDir() + '/' + token);
}

function sendResponse(sendFn, status, headers, body) {
	let reason = HTTP_STATUS_TEXT['' + status] || 'OK';
	let head = sprintf('Status: %d %s\r\n', status, reason);
	for (let h in headers)
		head += sprintf('%s: %s\r\n', h[0], h[1]);
	head += '\r\n';
	sendFn(head);
	if (body != null && length(body) > 0)
		sendFn(body);
}

function sendJSON(sendFn, status, data, extraHeaders) {
	let headers = [
		['Content-Type', 'application/json'],
		['Cache-Control', 'no-store'],
	];
	if (extraHeaders) {
		for (let h in extraHeaders)
			push(headers, h);
	}
	sendResponse(sendFn, status, headers, sprintf('%J\n', data));
}

function sendError(sendFn, status, msg) {
	sendJSON(sendFn, status, { error: msg });
}

function parseJSONBody(req) {
	let raw = req.readBody();
	if (raw == null)
		return { tooLarge: true };
	let trimmed = trim(raw);
	if (length(trimmed) == 0)
		return { error: 'Invalid request body' };
	try {
		let parsed = json(trimmed);
		if (type(parsed) != 'object')
			return { error: 'Invalid request body' };
		return { data: parsed };
	} catch (e) {
		return { error: 'Invalid request body' };
	}
}

function subnetOf(ip) {
	if (type(ip) != 'string')
		return '';
	let m = match(trim(ip), /^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})$/);
	if (!m)
		return '';
	return sprintf('%s.%s.%s.0/24', m[1], m[2], m[3]);
}

function handleLogin(req, sendFn) {
	if (req.method != 'POST')
		return sendError(sendFn, 405, 'Method not allowed');

	let body = parseJSONBody(req);
	if (body.tooLarge)
		return sendError(sendFn, 413, 'Request body too large');
	if (body.error)
		return sendError(sendFn, 400, 'Invalid request body');

	let pw = body.data.password;
	if (type(pw) != 'string')
		return sendError(sendFn, 400, 'Invalid request body');

	store.initializeAdminPassword('rosepinepink');
	let stored = store.getSetting('admin_password', 'rosepinepink');
	if (!verifyPassword(pw, '' + stored)) {
		store.appendLog('admin login FAIL');
		return sendError(sendFn, 401, 'Invalid credentials');
	}

	let sess = createSession();
	store.appendLog('admin login OK');
	let cookie = sprintf('%s=%s; Path=/; Max-Age=%d; Expires=%s; HttpOnly; SameSite=Strict',
		SESSION_COOKIE, sess.token, SESSION_TTL, formatCookieDate(sess.expires_at));
	return sendJSON(sendFn, 200, { status: 'success' }, [['Set-Cookie', cookie]]);
}

function handleLogout(req, sendFn) {
	deleteSession(req);
	let cookie = sprintf('%s=; Path=/; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT; HttpOnly; SameSite=Strict',
		SESSION_COOKIE);
	return sendJSON(sendFn, 200, { status: 'success' }, [['Set-Cookie', cookie]]);
}

function handleStats(sendFn) {
	let vouchers = store.loadVouchers(false);
	let now = time();
	let cur = gmtime(now);

	// Match Go's now.AddDate(0, -6, 0) calendar cutoff in UTC.
	let cutYear = cur.year;
	let cutMon = cur.mon - 6;
	while (cutMon <= 0) {
		cutMon += 12;
		cutYear -= 1;
	}
	let sixMonthsAgo = timegm({
		year: cutYear,
		mon: cutMon,
		mday: cur.mday,
		hour: cur.hour,
		min: cur.min,
		sec: cur.sec,
	}) ?? (now - 180 * 86400);

	let totalRevenue = 0.0;
	let activeVouchers = 0;
	let expiredCount = 0;
	let unusedCount = 0;
	let salesByMonth = {};
	let topPlans = {};
	let zoneCounts = {};

	for (let v in vouchers) {
		if (type(v) != 'object')
			continue;

		let price = +(v.price ?? 0);
		totalRevenue += price;

		if (type(v.name) == 'string' && length(v.name) > 0)
			topPlans[v.name] = (topPlans[v.name] ?? 0) + 1;

		if (v.is_used) {
			let zone = subnetOf(v.user_ip);
			if (length(zone) > 0)
				zoneCounts[zone] = (zoneCounts[zone] ?? 0) + 1;
		}

		let createdEpoch = store.parseISO(v.created_at);
		if (createdEpoch != null && createdEpoch > sixMonthsAgo) {
			let ct = gmtime(createdEpoch);
			let mkey = sprintf('%04d-%02d', ct.year, ct.mon);
			salesByMonth[mkey] = (salesByMonth[mkey] ?? 0.0) + price;
		}

		if (v.is_used) {
			let startEpoch = store.parseISO(v.start_time);
			let dur = int(v.duration ?? 0);
			if (startEpoch != null && now <= (startEpoch + (dur * 60)))
				activeVouchers++;
			else
				expiredCount++;
		} else {
			unusedCount++;
		}
	}

	let salesLabels = [];
	let salesData = [];
	for (let i = 5; i >= 0; i--) {
		let y = cur.year;
		let m = cur.mon - i;
		while (m <= 0) {
			m += 12;
			y -= 1;
		}
		let mkey = sprintf('%04d-%02d', y, m);
		push(salesLabels, MONTHS[m - 1]);
		push(salesData, salesByMonth[mkey] ?? 0);
	}

	let planList = [];
	for (let name, sales in topPlans)
		push(planList, { name, sales });
	sort(planList, (a, b) => (b.sales - a.sales) || (a.name < b.name ? -1 : a.name > b.name ? 1 : 0));

	let zoneLabels = sort(keys(zoneCounts));
	let zoneData = [];
	for (let z in zoneLabels)
		push(zoneData, zoneCounts[z]);

	return sendJSON(sendFn, 200, {
		total_revenue: totalRevenue,
		active_vouchers: activeVouchers,
		live_users: activeVouchers,
		sales_stats: { labels: salesLabels, data: salesData },
		voucher_status: { active: activeVouchers, expired: expiredCount, unused: unusedCount },
		top_plans: planList,
		traffic_by_zone: { labels: zoneLabels, data: zoneData },
	});
}

function handleVouchers(sendFn) {
	let vouchers = store.loadVouchers(false);
	// Reverse to return newest vouchers first (matches backend/database.go getVouchers).
	let rev = [];
	for (let i = length(vouchers) - 1; i >= 0; i--)
		push(rev, vouchers[i]);
	return sendJSON(sendFn, 200, rev);
}

function handleAdd(req, sendFn) {
	if (req.method != 'POST')
		return sendError(sendFn, 405, 'Method not allowed');

	let body = parseJSONBody(req);
	if (body.tooLarge)
		return sendError(sendFn, 413, 'Request body too large');
	if (body.error)
		return sendError(sendFn, 400, 'Invalid request body');

	let p = body.data;
	if (exists(p, 'duration') && int(p.duration ?? 0) < 0)
		return sendError(sendFn, 400, 'Invalid duration');

	let created = store.addVoucher(p);
	store.appendLog(sprintf('admin add id=%d code=%s dur=%d', created.id, created.code, created.duration));
	return sendJSON(sendFn, 200, created);
}

function handleDelete(req, sendFn) {
	if (req.method != 'POST')
		return sendError(sendFn, 405, 'Method not allowed');

	let body = parseJSONBody(req);
	if (body.tooLarge)
		return sendError(sendFn, 413, 'Request body too large');
	if (body.error || !exists(body.data, 'id'))
		return sendError(sendFn, 400, 'Invalid request body');

	let id = int(body.data.id);
	if (id <= 0)
		return sendError(sendFn, 400, 'Invalid request body');

	let ok = store.deleteVoucher(id);
	if (!ok)
		return sendError(sendFn, 404, 'Could not delete voucher');

	store.appendLog(sprintf('admin delete id=%d', id));
	return sendJSON(sendFn, 200, { status: 'success' });
}

function handleGetSettings(sendFn) {
	let raw = store.loadSettings(false);
	let defaults = store.getSettingsWithDefaults();
	let out = {
		currency_symbol: defaults.currency_symbol,
		brand_name: defaults.brand_name,
		active_theme: defaults.active_theme,
	};
	for (let k, v in raw) {
		if (k != 'admin_password' && !exists(out, k))
			out[k] = v;
	}
	return sendJSON(sendFn, 200, out);
}

function handleUpdateSettings(req, sendFn) {
	if (req.method != 'POST')
		return sendError(sendFn, 405, 'Method not allowed');

	let body = parseJSONBody(req);
	if (body.tooLarge)
		return sendError(sendFn, 413, 'Request body too large');
	if (body.error)
		return sendError(sendFn, 400, 'Invalid request body');

	let patch = {};
	let allowed = ['currency_symbol', 'active_theme', 'brand_name'];
	for (let k in allowed) {
		if (exists(body.data, k)) {
			if (type(body.data[k]) != 'string')
				return sendError(sendFn, 400, 'Invalid request body');
			patch[k] = body.data[k];
		}
	}

	if (length(keys(patch)) > 0) {
		store.withLock(function() {
			let cur = store.loadSettings(true);
			for (let k, v in patch)
				cur[k] = v;
			store.saveSettings(cur);
		});
	}

	return sendJSON(sendFn, 200, { status: 'success' });
}

function handleChangePassword(req, sendFn) {
	if (req.method != 'POST')
		return sendError(sendFn, 405, 'Method not allowed');

	let body = parseJSONBody(req);
	if (body.tooLarge)
		return sendError(sendFn, 413, 'Request body too large');
	if (body.error)
		return sendError(sendFn, 400, 'Invalid request body');

	let oldPw = body.data.old_password;
	let newPw = body.data.new_password;
	if (type(oldPw) != 'string' || type(newPw) != 'string')
		return sendError(sendFn, 400, 'Invalid request body');
	if (length(newPw) == 0)
		return sendError(sendFn, 400, 'New password cannot be empty');

	store.initializeAdminPassword('rosepinepink');
	let stored = store.getSetting('admin_password', 'rosepinepink');
	if (!verifyPassword(oldPw, '' + stored))
		return sendError(sendFn, 401, 'Incorrect old password');

	store.setSetting('admin_password', hashPassword(newPw));
	store.appendLog('admin password changed');
	return sendJSON(sendFn, 200, { status: 'success' });
}

function mimeForPath(path) {
	let dot = rindex(path, '.');
	if (dot < 0)
		return 'application/octet-stream';
	let ext = lc(substr(path, dot + 1));
	return MIME_TYPES[ext] ?? 'application/octet-stream';
}

function serveAdminStatic(req, route, sendFn) {
	if (route == '') {
		return sendResponse(sendFn, 302, [['Location', '/admin/']], '');
	}
	if (req.method != 'GET' && req.method != 'HEAD')
		return sendError(sendFn, 405, 'Method not allowed');

	let rel = (route == '/') ? '/index.html' : route;
	if (index(rel, '..') >= 0 || index(rel, '\\') >= 0 || index(rel, '\0') >= 0)
		return sendResponse(sendFn, 403, [['Content-Type', 'text/plain']], 'Forbidden\n');

	let adminRoot = getWebRoot() + '/admin';
	let target = adminRoot + rel;
	let st = fs.stat(target);
	if (st && st.type == 'directory') {
		target += '/index.html';
		st = fs.stat(target);
	}

	let acceptEnc = lc(req.headers['accept-encoding'] ?? '');
	let wantsGzip = index(acceptEnc, 'gzip') >= 0;
	let gzTarget = target + '.gz';
	let gzSt = fs.stat(gzTarget);
	let hasGz = gzSt && gzSt.type == 'file';
	let hasRaw = st && st.type == 'file';

	let useGzip = false;
	let inflateGz = false;
	let openPath = target;
	if (wantsGzip && hasGz) {
		useGzip = true;
		openPath = gzTarget;
	} else if (hasRaw) {
		openPath = target;
	} else if (hasGz && zlibMod && type(zlibMod.inflate) == 'function') {
		inflateGz = true;
		openPath = gzTarget;
	} else {
		return sendResponse(sendFn, 404, [['Content-Type', 'text/plain']], 'Not Found\n');
	}

	let data = fs.readfile(openPath);
	if (data == null)
		return sendResponse(sendFn, 500, [['Content-Type', 'text/plain']], 'Failed to read asset\n');

	if (inflateGz) {
		try {
			data = zlibMod.inflate(data);
		} catch (e) {
			data = null;
		}
		if (data == null)
			return sendResponse(sendFn, 500, [['Content-Type', 'text/plain']], 'Failed to decompress asset\n');
	}

	let headers = [
		['Content-Type', mimeForPath(target)],
		['Content-Length', '' + length(data)],
	];
	if (useGzip) {
		push(headers, ['Content-Encoding', 'gzip']);
	}
	if (hasGz) {
		push(headers, ['Vary', 'Accept-Encoding']);
	}
	if (index(rel, '/assets/') == 0)
		push(headers, ['Cache-Control', 'public, max-age=31536000, immutable']);
	else
		push(headers, ['Cache-Control', 'no-cache']);

	return sendResponse(sendFn, 200, headers, (req.method == 'HEAD') ? '' : data);
}

/** Normalize request path so /admin/*, /cgi-bin/admin/*, and /* all route identically. */
function normalizeRoute(rawPath) {
	let p = '' + (rawPath ?? '');
	let q = index(p, '?');
	if (q >= 0)
		p = substr(p, 0, q);
	if (substr(p, 0, 14) == '/cgi-bin/admin')
		p = substr(p, 14);
	else if (substr(p, 0, 6) == '/admin')
		p = substr(p, 6);
	return p;
}

const PROTECTED_ROUTES = {
	'/stats': (req, sendFn) => handleStats(sendFn),
	'/vouchers': (req, sendFn) => handleVouchers(sendFn),
	'/add': (req, sendFn) => handleAdd(req, sendFn),
	'/delete': (req, sendFn) => handleDelete(req, sendFn),
	'/settings': (req, sendFn) => handleGetSettings(sendFn),
	'/update-settings': (req, sendFn) => handleUpdateSettings(req, sendFn),
	'/change-password': (req, sendFn) => handleChangePassword(req, sendFn),
};

function handleRequest(req, sendFn) {
	try {
		let route = normalizeRoute(req.path);

		if (route == '/login')
			return handleLogin(req, sendFn);
		if (route == '/logout')
			return handleLogout(req, sendFn);

		let handler = PROTECTED_ROUTES[route];
		if (handler) {
			if (!isAuthorized(req))
				return sendError(sendFn, 401, 'Unauthorized');
			return handler(req, sendFn);
		}

		return serveAdminStatic(req, route, sendFn);
	} catch (e) {
		store.appendLog('ERROR admin_api: ' + (e?.message ?? e));
		return sendError(sendFn, 500, 'Internal server error');
	}
}

function normalizeHeaders(envHeaders, fallbacks) {
	let out = {};
	if (type(envHeaders) == 'object') {
		for (let k, v in envHeaders)
			out[lc(k)] = '' + v;
	}
	if (type(fallbacks) == 'object') {
		for (let k, v in fallbacks) {
			if (v != null && length('' + v) > 0 && !exists(out, k))
				out[k] = '' + v;
		}
	}
	return out;
}

function handleUhttpd(env, uh) {
	let headers = normalizeHeaders(env?.headers, {
		cookie: env?.HTTP_COOKIE,
		'accept-encoding': env?.HTTP_ACCEPT_ENCODING,
		'content-length': env?.CONTENT_LENGTH,
		'content-type': env?.CONTENT_TYPE,
	});
	let cl = int(headers['content-length'] ?? env?.CONTENT_LENGTH ?? 0);
	let rawPath = env?.REQUEST_URI || ((env?.SCRIPT_NAME ?? '') + (env?.PATH_INFO ?? ''));

	let req = {
		method: uc(env?.REQUEST_METHOD ?? 'GET'),
		path: rawPath,
		headers: headers,
		readBody: function() {
			if (cl > MAX_BODY_BYTES)
				return null;
			if (cl <= 0)
				return '';
			let buf = '';
			while (length(buf) < cl) {
				let chunk = uh.recv(cl - length(buf));
				if (chunk == null || length(chunk) == 0)
					break;
				buf += chunk;
			}
			return buf;
		},
	};

	return handleRequest(req, (s) => uh.send(s));
}

function handleCGI() {
	let headers = normalizeHeaders(null, {
		cookie: getenv('HTTP_COOKIE'),
		'accept-encoding': getenv('HTTP_ACCEPT_ENCODING'),
		'content-length': getenv('CONTENT_LENGTH'),
		'content-type': getenv('CONTENT_TYPE'),
	});
	let cl = int(headers['content-length'] ?? 0);
	let rawPath = getenv('REQUEST_URI') || ((getenv('SCRIPT_NAME') ?? '') + (getenv('PATH_INFO') ?? ''));

	let req = {
		method: uc(getenv('REQUEST_METHOD') ?? 'GET'),
		path: rawPath,
		headers: headers,
		readBody: function() {
			if (cl > MAX_BODY_BYTES)
				return null;
			if (cl > 0) {
				let buf = '';
				while (length(buf) < cl) {
					let need = cl - length(buf);
					let chunk = fs.stdin.read(need > 4096 ? 4096 : need);
					if (chunk == null || length(chunk) == 0)
						break;
					buf += chunk;
				}
				return buf;
			}
			if (uc(getenv('REQUEST_METHOD') ?? 'GET') == 'POST') {
				let buf = fs.stdin.read(MAX_BODY_BYTES + 1);
				if (buf && length(buf) > MAX_BODY_BYTES)
					return null;
				return buf ?? '';
			}
			return '';
		},
	};

	return handleRequest(req, (s) => print(s));
}

return {
	SESSION_COOKIE,
	SESSION_TTL,
	normalizeRoute,
	hashPassword,
	verifyPassword,
	handleRequest,
	handleUhttpd,
	handleCGI,
};
