/**
 * Shared JSON store, file locking, atomic persistence, and voucher validation
 * for RoseNet Captive Portal on OpenWrt 24.10+ (ucode).
 *
 * Schema parity with legacy Go backend (backend/database.go & backend/main.go).
 */

import * as fs from 'fs';

const DEFAULT_SETTINGS = {
	admin_password: 'rosepinepink',
	currency_symbol: '$',
	brand_name: 'RoseNet',
	active_theme: 'default',
};

const MAX_LOG_BYTES = 65536;
const LOG_KEEP_BYTES = 32768;

/** Resolve data directory: ROSENET_DATA_DIR env, /data on router, or ./data locally. */
function getDataDir() {
	let envDir = getenv('ROSENET_DATA_DIR');
	if (envDir && length(envDir) > 0)
		return envDir;
	if (fs.stat('/data'))
		return '/data';
	return 'data';
}

function getVoucherDBPath() {
	return getDataDir() + '/voucher.json';
}

function getSettingsPath() {
	return getDataDir() + '/settings.json';
}

/** Resolve lock file path in tmpfs (/tmp) to avoid flash wear. */
function getLockFile() {
	let envLock = getenv('ROSENET_LOCK_FILE');
	if (envLock && length(envLock) > 0)
		return envLock;
	if (fs.stat('/tmp'))
		return '/tmp/rosenet.lock';
	return getDataDir() + '/.rosenet.lock';
}

/** Resolve log file path in tmpfs (/tmp) to avoid flash wear. */
function getLogFile() {
	let envLog = getenv('ROSENET_LOG_FILE');
	if (envLog && length(envLog) > 0)
		return envLog;
	if (fs.stat('/tmp'))
		return '/tmp/voucher.log';
	return getDataDir() + '/voucher.log';
}

/** Recursively ensure directory exists. */
function ensureDir(dir) {
	if (!dir || dir == '.' || dir == '/' || fs.stat(dir))
		return true;
	let parent = fs.dirname(dir);
	if (parent && parent != dir)
		ensureDir(parent);
	return fs.mkdir(dir, 0755) || !!fs.stat(dir);
}

/** Return unique process/timestamp suffix for temp files. */
function getUniqueSuffix() {
	let pid = fs.readlink('/proc/self');
	if (pid)
		return pid;
	let c = clock(true);
	return sprintf('%d_%d', c ? c[0] : time(), c ? c[1] : 0);
}

/** Keep /tmp log bounded (default 64 KB) by retaining the newest half on overflow. */
function rotateLogIfNeeded(path, maxBytes, keepBytes) {
	let limit = (maxBytes != null && maxBytes > 0) ? int(maxBytes) : MAX_LOG_BYTES;
	let keep = (keepBytes != null && keepBytes > 0) ? int(keepBytes) : LOG_KEEP_BYTES;
	if (keep >= limit)
		keep = int(limit / 2);

	let st = fs.stat(path);
	if (!st || st.size < limit)
		return false;

	let fp = fs.open(path, 'r');
	if (!fp)
		return false;

	let offset = (st.size > keep) ? (st.size - keep) : 0;
	if (offset > 0)
		fp.seek(offset, 0);
	let tail = fp.read('all') ?? '';
	fp.close();

	if (offset > 0) {
		let nl = index(tail, '\n');
		if (nl >= 0)
			tail = substr(tail, nl + 1);
	}

	let tmp = path + '.tmp.' + getUniqueSuffix();
	let out = fs.open(tmp, 'w', 0644);
	if (!out)
		return false;
	out.write(tail);
	out.flush();
	out.close();

	if (!fs.rename(tmp, path)) {
		fs.unlink(tmp);
		return false;
	}
	return true;
}

/**
 * Execute fn() while holding an exclusive lock on /tmp/rosenet.lock.
 * Uses flock('x') with an atomic mkdir spinlock fallback.
 */
function withLock(fn) {
	let lockPath = getLockFile();
	ensureDir(fs.dirname(lockPath));

	let fp = fs.open(lockPath, 'a+', 0644);
	if (fp && fp.lock('x')) {
		let ok = true, res, err;
		try {
			res = fn();
		} catch (e) {
			ok = false;
			err = e;
		}
		fp.lock('u');
		fp.close();
		if (!ok)
			die(err?.message ?? err);
		return res;
	}
	if (fp)
		fp.close();

	// Fallback spinlock if flock is unsupported on the underlying filesystem.
	let spinDir = lockPath + '.dir';
	let acquired = false;
	for (let i = 0; i < 200; i++) {
		if (fs.mkdir(spinDir, 0700)) {
			acquired = true;
			break;
		}
		sleep(25);
	}
	if (!acquired)
		die('Failed to acquire lock: ' + lockPath);

	let ok = true, res, err;
	try {
		res = fn();
	} catch (e) {
		ok = false;
		err = e;
	}
	fs.rmdir(spinDir);
	if (!ok)
		die(err?.message ?? err);
	return res;
}

/** Format an epoch timestamp as UTC ISO-8601 (RFC3339). */
function nowISO(epoch) {
	let t = gmtime(epoch ?? time());
	return sprintf('%04d-%02d-%02dT%02d:%02d:%02dZ',
		t.year, t.mon, t.mday, t.hour, t.min, t.sec);
}

/** Append a single line to /tmp/voucher.log, rotating when size reaches 64 KB. */
function appendLog(message, maxBytes) {
	try {
		let logPath = getLogFile();
		ensureDir(fs.dirname(logPath));
		rotateLogIfNeeded(logPath, maxBytes);
		let clean = trim(replace('' + (message ?? ''), /[\r\n]+/g, ' '));
		let fp = fs.open(logPath, 'a', 0644);
		if (fp) {
			fp.write(sprintf('[%s] %s\n', nowISO(), clean));
			fp.close();
		}
	} catch (e) {
		// Logging in tmpfs is best-effort and must never fail caller workflows.
	}
}

/**
 * Parse an ISO-8601 / RFC3339 timestamp string into UTC epoch seconds.
 * Handles Z, [+-]HH:MM offsets, fractional seconds, and Go zero timestamps.
 * Returns null if empty, zero, or unparseable.
 */
function parseISO(str) {
	if (type(str) != 'string' || length(str) == 0)
		return null;

	let m = match(trim(str), /^([0-9]{4})-([0-9]{2})-([0-9]{2})[T ]([0-9]{2}):([0-9]{2})(:([0-9]{2}))?(\.[0-9]+)?(Z|[+-][0-9]{2}:?[0-9]{2})?$/);
	if (!m)
		return null;

	let year = int(m[1]);
	if (year <= 1)
		return null;

	let spec = {
		year: year,
		mon: int(m[2]),
		mday: int(m[3]),
		hour: int(m[4]),
		min: int(m[5]),
		sec: m[7] ? int(m[7]) : 0,
	};

	let tz = m[9];
	if (!tz)
		return timelocal(spec);

	let epoch = timegm(spec);
	if (epoch == null)
		return null;

	if (tz == 'Z')
		return epoch;

	let tm = match(tz, /^([+-])([0-9]{2}):?([0-9]{2})$/);
	if (!tm)
		return null;

	let offset = (int(tm[2]) * 3600) + (int(tm[3]) * 60);
	return (tm[1] == '+') ? (epoch - offset) : (epoch + offset);
}

/** Read and parse a JSON file safely, returning fallback on missing/corrupt data. */
function readJSONFile(path, expectedType, fallback, backupCorrupt) {
	if (!fs.stat(path))
		return fallback;

	let raw = fs.readfile(path);
	if (raw == null) {
		warn(sprintf('Failed to read %s: %s\n', path, fs.error() || 'unknown error'));
		return fallback;
	}

	let trimmed = trim(raw);
	if (length(trimmed) == 0)
		return fallback;

	try {
		let parsed = json(trimmed);
		if (type(parsed) == expectedType)
			return parsed;
		let msg = sprintf('Unexpected JSON type in %s (expected %s, got %s)', path, expectedType, type(parsed));
		warn(msg + '\n');
		appendLog('WARN ' + msg);
	} catch (e) {
		let msg = sprintf('Malformed JSON in %s: %s', path, e?.message ?? e);
		warn(msg + '\n');
		appendLog('WARN ' + msg);
	}

	if (backupCorrupt) {
		let backupPath = path + '.corrupt.' + getUniqueSuffix();
		fs.rename(path, backupPath);
	}
	return fallback;
}

/** Write data atomically as pretty JSON via temp file + flush + rename. */
function writeAtomicJSON(path, data) {
	let dir = fs.dirname(path);
	ensureDir(dir);

	let base = fs.basename(path);
	let tmp = sprintf('%s/.%s.tmp.%s', dir || '.', base, getUniqueSuffix());

	let fp = fs.open(tmp, 'w', 0644);
	if (!fp)
		die('Failed to open temp file for write: ' + (fs.error() || tmp));

	let written = fp.write(sprintf('%.2J\n', data));
	let flushed = fp.flush();
	fp.close();

	if (written == null || !flushed) {
		fs.unlink(tmp);
		die('Failed to write temp file: ' + (fs.error() || tmp));
	}

	if (!fs.rename(tmp, path)) {
		fs.unlink(tmp);
		die('Failed to rename temp file: ' + (fs.error() || path));
	}

	return true;
}

function loadVouchers(backupCorrupt) {
	return readJSONFile(getVoucherDBPath(), 'array', [], !!backupCorrupt);
}

function saveVouchers(vouchers) {
	return writeAtomicJSON(getVoucherDBPath(), vouchers);
}

function loadSettings(backupCorrupt) {
	return readJSONFile(getSettingsPath(), 'object', {}, !!backupCorrupt);
}

function saveSettings(settings) {
	return writeAtomicJSON(getSettingsPath(), settings);
}

function getSettingsWithDefaults() {
	let s = loadSettings(false);
	return {
		admin_password: (type(s.admin_password) == 'string' && length(s.admin_password) > 0) ? s.admin_password : DEFAULT_SETTINGS.admin_password,
		currency_symbol: (type(s.currency_symbol) == 'string' && length(s.currency_symbol) > 0) ? s.currency_symbol : DEFAULT_SETTINGS.currency_symbol,
		brand_name: (type(s.brand_name) == 'string' && length(s.brand_name) > 0) ? s.brand_name : DEFAULT_SETTINGS.brand_name,
		active_theme: (type(s.active_theme) == 'string' && length(s.active_theme) > 0) ? s.active_theme : DEFAULT_SETTINGS.active_theme,
	};
}

function getSetting(key, fallback) {
	let s = loadSettings(false);
	if (exists(s, key) && s[key] != null && s[key] != '')
		return s[key];
	if (fallback != null)
		return fallback;
	return DEFAULT_SETTINGS[key];
}

function setSetting(key, value) {
	return withLock(function() {
		let s = loadSettings(true);
		s[key] = '' + value;
		saveSettings(s);
		return s;
	});
}

function initializeAdminPassword(defaultPass) {
	let s = loadSettings(false);
	if (exists(s, 'admin_password') && length('' + s.admin_password) > 0)
		return true;
	return withLock(function() {
		let cur = loadSettings(true);
		if (!exists(cur, 'admin_password') || length('' + cur.admin_password) == 0) {
			cur.admin_password = defaultPass || DEFAULT_SETTINGS.admin_password;
			saveSettings(cur);
		}
		return true;
	});
}

/** Generate 8 lowercase hex characters from /dev/urandom (fallback to clock). */
function generateVoucherCode() {
	let fp = fs.open('/dev/urandom', 'r');
	if (fp) {
		let bytes = fp.read(4);
		fp.close();
		if (bytes && length(bytes) == 4)
			return hexenc(bytes);
	}
	let c = clock(true);
	return sprintf('%08x', (c ? (c[0] ^ c[1]) : time()) & 0xffffffff);
}

/** Compute OpenNDS download_quota in kB from voucher data_limit (MB). */
function downQuotaKB(voucher) {
	let mb = int(voucher?.data_limit ?? 0);
	return (mb > 0) ? (mb * 1024) : 0;
}

/**
 * Validate a voucher code against the exact rules of backend/main.go validateVoucher().
 * Returns { voucher, index, error }.
 */
function validateVoucher(vouchers, code, nowEpoch) {
	let now = nowEpoch ?? time();
	let cleanCode = trim('' + (code ?? ''));
	if (length(cleanCode) == 0)
		return { error: 'Voucher code is required' };

	let found = null;
	let idx = -1;
	for (let i = 0; i < length(vouchers); i++) {
		if (vouchers[i]?.code == cleanCode) {
			found = vouchers[i];
			idx = i;
			break;
		}
	}

	if (!found)
		return { error: 'Invalid voucher code' };

	if (!found.is_reusable && found.is_used)
		return { error: 'Voucher has already been used' };

	let expEpoch = parseISO(found.expiration);
	if (expEpoch != null && now > expEpoch)
		return { error: 'Voucher has expired' };

	let duration = int(found.duration ?? 0);
	if (found.is_used && duration > 0) {
		let startEpoch = parseISO(found.start_time);
		if (startEpoch != null && now > startEpoch + (duration * 60))
			return { error: 'Voucher access duration has expired' };
	}

	return { voucher: found, index: idx, error: null };
}

/**
 * Find an active, unexpired voucher bound to mac (read-only, never writes flash).
 * Returns { remaining_minutes, up_rate, down_rate, up_quota, down_quota, voucher } or null.
 */
function checkActiveByMac(mac, nowEpoch) {
	let cleanMac = lc(trim('' + (mac ?? '')));
	if (length(cleanMac) == 0)
		return null;

	let now = nowEpoch ?? time();
	let vouchers = loadVouchers(false);
	let best = null;
	let bestRemSecs = 0;

	for (let v in vouchers) {
		if (!v || !v.is_used)
			continue;
		if (lc(trim('' + (v.user_mac ?? ''))) != cleanMac)
			continue;

		let duration = int(v.duration ?? 0);
		if (duration <= 0)
			continue;

		let startEpoch = parseISO(v.start_time);
		if (startEpoch == null)
			continue;

		let expEpoch = parseISO(v.expiration);
		if (expEpoch != null && now >= expEpoch)
			continue;

		let remSecs = (startEpoch + (duration * 60)) - now;
		if (remSecs <= 0)
			continue;

		if (remSecs > bestRemSecs) {
			bestRemSecs = remSecs;
			best = v;
		}
	}

	if (!best)
		return null;

	let remMins = int(bestRemSecs / 60);
	if (remMins < 1)
		remMins = 1;

	return {
		remaining_minutes: remMins,
		up_rate: 0,
		down_rate: 0,
		up_quota: 0,
		down_quota: downQuotaKB(best),
		voucher: best,
	};
}

/**
 * Validate and redeem a voucher code under exclusive lock.
 * Only writes voucher.json on first-use mutation.
 */
function redeemVoucher(code, ip, mac, nowEpoch) {
	return withLock(function() {
		let now = nowEpoch ?? time();
		let vouchers = loadVouchers(true);
		let res = validateVoucher(vouchers, code, now);
		if (res.error)
			return { ok: false, error: res.error };

		let v = res.voucher;
		if (!v.is_used) {
			v.is_used = true;
			v.start_time = nowISO(now);
			v.user_ip = trim('' + (ip ?? ''));
			v.user_mac = trim('' + (mac ?? ''));
			saveVouchers(vouchers);
		}

		return {
			ok: true,
			duration: int(v.duration ?? 0),
			up_rate: 0,
			down_rate: 0,
			up_quota: 0,
			down_quota: downQuotaKB(v),
			voucher: v,
		};
	});
}

/** Add a new voucher under exclusive lock, auto-incrementing id and setting created_at. */
function addVoucher(payload) {
	return withLock(function() {
		let vouchers = loadVouchers(true);
		let maxID = 0;
		for (let v in vouchers) {
			let vid = int(v?.id ?? 0);
			if (vid > maxID)
				maxID = vid;
		}

		let code = trim('' + (payload?.code ?? ''));
		if (length(code) == 0)
			code = generateVoucherCode();

		let name = trim('' + (payload?.name ?? ''));
		if (length(name) == 0)
			name = code;

		let created = {
			id: maxID + 1,
			code: code,
			name: name,
			duration: int(payload?.duration ?? 0),
			is_reusable: !!payload?.is_reusable,
			is_used: false,
			created_at: nowISO(),
		};

		let price = +payload?.price;
		if (price > 0)
			created.price = price;

		let dataLimit = int(payload?.data_limit ?? 0);
		if (dataLimit > 0)
			created.data_limit = dataLimit;

		if (type(payload?.expiration) == 'string' && length(trim(payload.expiration)) > 0)
			created.expiration = trim(payload.expiration);

		push(vouchers, created);
		saveVouchers(vouchers);
		return created;
	});
}

/** Delete voucher by id under exclusive lock. Returns true if deleted, false if not found. */
function deleteVoucher(id) {
	let targetID = int(id);
	return withLock(function() {
		let vouchers = loadVouchers(true);
		let next = [];
		let found = false;
		for (let v in vouchers) {
			if (!found && int(v?.id ?? 0) == targetID) {
				found = true;
				continue;
			}
			push(next, v);
		}
		if (!found)
			return false;
		saveVouchers(next);
		return true;
	});
}

return {
	DEFAULT_SETTINGS,
	MAX_LOG_BYTES,
	getDataDir,
	getVoucherDBPath,
	getSettingsPath,
	getLockFile,
	getLogFile,
	rotateLogIfNeeded,
	appendLog,
	withLock,
	nowISO,
	parseISO,
	loadVouchers,
	saveVouchers,
	loadSettings,
	saveSettings,
	getSettingsWithDefaults,
	getSetting,
	setSetting,
	initializeAdminPassword,
	generateVoucherCode,
	downQuotaKB,
	validateVoucher,
	checkActiveByMac,
	redeemVoucher,
	addVoucher,
	deleteVoucher,
};
