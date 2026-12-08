#!/usr/bin/ucode -T
{%
/**
 * RoseNet Admin REST API entrypoint for uhttpd-mod-ucode (and CGI via -T).
 *
 * uhttpd-mod-ucode compiles this file in template mode and invokes
 * global.handle_request(env). When executed standalone via CGI (`ucode -T`),
 * it dispatches directly through api.handleCGI().
 */
'use strict';

import * as fs from 'fs';

const scriptDir = fs.dirname(sourcepath(0));
unshift(REQUIRE_SEARCH_PATH, scriptDir + '/*.uc', scriptDir + '/../lib/*.uc');
const api = require('admin_api');

if (type(global.uhttpd) == 'object') {
	global.handle_request = function(env) {
		api.handleUhttpd(env, global.uhttpd);
	};
} else {
	api.handleCGI();
}
%}
