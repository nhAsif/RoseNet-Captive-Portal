#!/usr/bin/ucode
/**
 * CLI helper invoked by OpenNDS ThemeSpec (theme_rosenet.sh) and custombinauth.sh.
 *
 * Subcommands:
 *   check <mac>
 *       -> OK <rem_mins> <up_rate> <down_rate> <up_quota_kB> <down_quota_kB> (exit 0) | NONE (exit 1)
 *   redeem <code> <ip> <mac>
 *       -> OK <dur_mins> <up_rate> <down_rate> <up_quota_kB> <down_quota_kB> (exit 0) | ERR <msg> (exit 1)
 *   theme-info
 *       -> <active_theme>\t<brand_name> (exit 0)
 *   render <fas> [error_msg] [client_ip] [client_mac] [voucher_val]
 *       -> Outputs active HTML theme with placeholders safely substituted (exit 0)
 *   render-status <kind> <fas> [arg1] [arg2]
 *       -> Outputs styled standalone status/terms/busy HTML page (exit 0)
 */

import * as fs from 'fs';

const scriptDir = fs.dirname(sourcepath(0));
unshift(REQUIRE_SEARCH_PATH, scriptDir + '/*.uc');
const store = require('store');

/** Strip control characters (tabs/newlines) so shell output stays single-line safe. */
function sanitizeLine(val) {
	return trim(replace('' + (val ?? ''), /[\t\r\n]+/g, ' '));
}

/** Escape HTML special characters for safe template substitution. */
function htmlEscape(val) {
	let s = '' + (val ?? '');
	s = join('&amp;', split(s, '&'));
	s = join('&lt;', split(s, '<'));
	s = join('&gt;', split(s, '>'));
	s = join('&quot;', split(s, '"'));
	s = join('&#39;', split(s, "'"));
	return s;
}

/** Literal substring replacement with zero regex/backreference interpretation. */
function replaceLiteral(haystack, needle, replacement) {
	return join(replacement, split(haystack, needle));
}

/** Decode %XX sequences safely in URL strings. */
function percentDecode(val) {
	return replace('' + (val ?? ''), /%([0-9A-Fa-f]{2})/g, function(m, hex) {
		return hexdec(hex) ?? m;
	});
}

/** Validate and return safe http(s) URL, or empty string if unsafe/empty. */
function safeHttpUrl(raw) {
	let decoded = trim(percentDecode(raw));
	if (match(decoded, /^https?:\/\/[^\s"'<>]+$/i))
		return decoded;
	return '';
}

/** Resolve themes directory across router (/www/voucher/themes) and local dev. */
function getThemesDir() {
	let envDir = getenv('ROSENET_THEMES_DIR');
	if (envDir && length(envDir) > 0)
		return envDir;
	if (fs.stat('/www/voucher/themes'))
		return '/www/voucher/themes';
	return 'frontend/themes';
}

/** Load active theme HTML template, falling back safely to default.html. */
function loadThemeTemplate(themeName) {
	let dir = getThemesDir();
	let clean = match(trim('' + (themeName ?? '')), /^[a-zA-Z0-9_-]+$/) ? trim('' + themeName) : 'default';
	let path = sprintf('%s/%s.html', dir, clean);
	if (!fs.stat(path))
		path = sprintf('%s/default.html', dir);

	let html = fs.readfile(path);
	if (html != null)
		return html;

	return '<!DOCTYPE html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>{{BRAND}}</title></head>' +
		'<body style="font-family:sans-serif;background:#0f1115;color:#fff;display:flex;justify-content:center;align-items:center;min-height:100vh;margin:0">' +
		'<form action="/opennds_preauth/" method="get" style="background:#181b22;padding:2rem;border-radius:12px;max-width:360px;width:90%;text-align:center">' +
		'<h2>{{BRAND}}</h2><input type="hidden" name="fas" value="{{FAS}}"><input type="hidden" name="submitted" value="1">' +
		'<input type="text" name="voucher" value="{{VOUCHER}}" placeholder="Voucher Code" required style="width:100%;padding:.75rem;margin:.75rem 0;box-sizing:border-box">' +
		'<button type="submit" style="width:100%;padding:.75rem;background:#f7931a;color:#fff;border:0;border-radius:6px;font-weight:bold">Connect</button>' +
		'<p style="color:#ff4b4b;margin-top:1rem">{{ERROR_MSG}}</p></form></body></html>';
}

/** Render a standalone, zero-JS styled HTML page for post-auth, terms, or errors. */
function renderStatusPage(kind, fas, arg1, arg2) {
	let s = store.getSettingsWithDefaults();
	let brand = htmlEscape(s.brand_name || 'RoseNet');
	let escFas = htmlEscape(fas || '');
	let safeOrigin = safeHttpUrl(arg2 || arg1 || '');
	let escOrigin = htmlEscape(safeOrigin);

	let heading = '';
	let body = '';
	let actions = '';
	let accent = '#f7931a';

	if (kind == 'success') {
		let mins = int(arg1 ?? 0);
		heading = 'Connected to ' + brand;
		body = mins > 0
			? sprintf('<p>Your voucher is active. You have <strong>%d minute%s</strong> of internet access.</p>', mins, mins == 1 ? '' : 's')
			: '<p>Your internet session is now active. You may browse normally.</p>';
		if (length(escOrigin) > 0) {
			body += sprintf('<p class="muted">Originally requested: <span>%s</span></p>', escOrigin);
			actions = sprintf('<a class="btn" href="%s">Continue to Site</a>', escOrigin);
		}
		accent = '#22c55e';
	} else if (kind == 'authenticated') {
		heading = 'Already Connected';
		body = '<p>You are already logged in and have active access to the internet.</p>';
		if (length(escOrigin) > 0)
			actions = sprintf('<a class="btn" href="%s">Continue to Site</a>', escOrigin);
		accent = '#22c55e';
	} else if (kind == 'fail') {
		accent = '#ef4444';
		heading = 'Authentication Failed';
		body = '<p>Unable to activate your session. Your portal request may have timed out.</p>';
		if (length(escFas) > 0) {
			actions = sprintf(
				'<form action="/opennds_preauth/" method="get"><input type="hidden" name="fas" value="%s"><button class="btn" type="submit">Try Again</button></form>',
				escFas
			);
		} else if (length(escOrigin) > 0) {
			actions = sprintf('<a class="btn" href="%s">Try Again</a>', escOrigin);
		}
	} else if (kind == 'terms') {
		heading = 'Terms of Service';
		body = '<div class="terms">' +
			'<p><strong>Acceptable Use:</strong> Internet access is provided for lawful use only. Do not abuse bandwidth, attempt unauthorized access, or disrupt network services.</p>' +
			'<p><strong>Privacy:</strong> Device network identifiers (IP and MAC address) and voucher redemption timestamps are recorded solely to manage session access and quotas.</p>' +
			'<p><strong>Disclaimer:</strong> Service is provided as-is without warranty; access may be terminated for policy violations.</p>' +
			'</div>';
		if (length(escFas) > 0) {
			actions = sprintf(
				'<form action="/opennds_preauth/" method="get"><input type="hidden" name="fas" value="%s"><button class="btn" type="submit">Back to Login</button></form>',
				escFas
			);
		}
	} else {
		accent = '#f7931a';
		heading = 'Portal Busy';
		body = '<p>The hotspot portal is temporarily busy. Please wait a few seconds and try again.</p>';
		if (length(escFas) > 0) {
			actions = sprintf(
				'<form action="/opennds_preauth/" method="get"><input type="hidden" name="fas" value="%s"><button class="btn" type="submit">Retry</button></form>',
				escFas
			);
		}
	}

	return sprintf(
		'<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">' +
		'<meta http-equiv="Cache-Control" content="no-cache, no-store, must-revalidate">' +
		'<title>%s</title><style>' +
		'*{box-sizing:border-box;margin:0;padding:0}' +
		'body{background:#030304;color:#fff;font-family:system-ui,-apple-system,Segoe UI,Roboto,sans-serif;min-height:100vh;display:flex;align-items:center;justify-content:center;padding:1.25rem}' +
		'.card{background:#0f1115;border:1px solid rgba(255,255,255,.08);border-radius:1.25rem;padding:2.25rem 1.75rem;max-width:440px;width:100%%;text-align:center;box-shadow:0 20px 45px rgba(0,0,0,.5)}' +
		'.badge{display:inline-block;padding:.3rem .8rem;border-radius:999px;font-size:.75rem;font-weight:700;letter-spacing:.1em;text-transform:uppercase;background:rgba(255,255,255,.06);color:%s;margin-bottom:1rem}' +
		'h1{font-size:1.5rem;margin-bottom:.75rem}p{color:#cbd5e1;font-size:.95rem;line-height:1.55;margin-bottom:1rem}' +
		'.muted{font-size:.8rem;color:#94a3b8;word-break:break-all}.terms{text-align:left;font-size:.85rem;margin-bottom:1.25rem}' +
		'.btn{display:inline-block;width:100%%;padding:.9rem 1.25rem;border-radius:999px;border:0;background:%s;color:#fff;font-weight:700;font-size:.95rem;text-decoration:none;cursor:pointer;margin-top:.5rem}' +
		'.footer{margin-top:1.5rem;font-size:.75rem;color:#64748b}' +
		'</style></head><body><main class="card"><div class="badge">%s</div><h1>%s</h1>%s%s' +
		'<div class="footer">Powered by %s</div></main></body></html>\n',
		brand, accent, accent, brand, heading, body, actions, brand
	);
}

const cmd = ARGV[0];

if (cmd == 'check') {
	let mac = ARGV[1] ?? '';
	let active = store.checkActiveByMac(mac);
	if (!active) {
		print("NONE\n");
		exit(1);
	}
	printf("OK %d %d %d %d %d\n",
		active.remaining_minutes,
		active.up_rate,
		active.down_rate,
		active.up_quota,
		active.down_quota);
	exit(0);
}

if (cmd == 'redeem') {
	let code = ARGV[1] ?? '';
	let ip = ARGV[2] ?? '';
	let mac = ARGV[3] ?? '';
	let res = store.redeemVoucher(code, ip, mac);
	if (!res.ok) {
		let errMsg = sanitizeLine(res.error || 'Voucher redemption failed');
		store.appendLog(sprintf('redeem FAIL code=%s ip=%s mac=%s reason=%s',
			sanitizeLine(code), sanitizeLine(ip), sanitizeLine(mac), errMsg));
		printf("ERR %s\n", errMsg);
		exit(1);
	}
	store.appendLog(sprintf('redeem OK code=%s ip=%s mac=%s dur=%dm quota=%dkB',
		sanitizeLine(code), sanitizeLine(ip), sanitizeLine(mac), res.duration, res.down_quota));
	printf("OK %d %d %d %d %d\n",
		res.duration,
		res.up_rate,
		res.down_rate,
		res.up_quota,
		res.down_quota);
	exit(0);
}

if (cmd == 'theme-info') {
	let s = store.getSettingsWithDefaults();
	let theme = sanitizeLine(s.active_theme || 'default');
	let brand = sanitizeLine(s.brand_name || 'RoseNet');
	if (length(theme) == 0)
		theme = 'default';
	if (length(brand) == 0)
		brand = 'RoseNet';
	printf("%s\t%s\n", theme, brand);
	exit(0);
}

if (cmd == 'render') {
	let fas = ARGV[1] ?? '';
	let errMsg = ARGV[2] ?? '';
	let clientIP = ARGV[3] ?? '';
	let clientMAC = ARGV[4] ?? '';
	let voucherVal = ARGV[5] ?? '';

	let s = store.getSettingsWithDefaults();
	let html = loadThemeTemplate(s.active_theme);

	html = replaceLiteral(html, '{{BRAND}}', htmlEscape(s.brand_name || 'RoseNet'));
	html = replaceLiteral(html, '{{FAS}}', htmlEscape(fas));
	html = replaceLiteral(html, '{{ERROR_MSG}}', htmlEscape(errMsg));
	html = replaceLiteral(html, '{{CLIENT_IP}}', htmlEscape(clientIP));
	html = replaceLiteral(html, '{{CLIENT_MAC}}', htmlEscape(clientMAC));
	html = replaceLiteral(html, '{{VOUCHER}}', htmlEscape(voucherVal));

	print(html);
	exit(0);
}

if (cmd == 'render-status') {
	let kind = ARGV[1] ?? 'busy';
	let fas = ARGV[2] ?? '';
	let arg1 = ARGV[3] ?? '';
	let arg2 = ARGV[4] ?? '';
	print(renderStatusPage(kind, fas, arg1, arg2));
	exit(0);
}

printf("ERR Unknown command\n");
exit(2);
