#!/bin/sh
# RoseNet Captive Portal — OpenNDS ThemeSpec
# Sourced by /usr/lib/opennds/libopennds.sh when login_option_enabled = '3'.

title="theme_rosenet"
VOUCHER_UC="${ROSENET_VOUCHER_UC:-/usr/libexec/rosenet/voucher.uc}"
UCODE_BIN="${ROSENET_UCODE_BIN:-ucode}"

# Self-contained HTML templates emit full documents, so header/footer are no-ops.
header() {
	:
}

footer() {
	exit 0
}

read_terms() {
	:
}

decode_originurl() {
	if [ -n "${originurl:-}" ]; then
		htmlentitydecode "$originurl"
		originurl="$entitydecoded"
	fi
}

render_login_page() {
	"$UCODE_BIN" "$VOUCHER_UC" render "${fas:-}" "${1:-}" "${clientip:-}" "${clientmac:-}" "${2:-}"
}

parse_and_auth() {
	_status_line="$1"
	_log_label="$2"
	_custom_str="${3:-}"

	set -f
	set -- $_status_line
	set +f

	_tag="${1:-}"
	_mins="${2:-0}"
	_up_rate="${3:-0}"
	_down_rate="${4:-0}"
	_up_quota="${5:-0}"
	_down_quota="${6:-0}"

	if [ "$_tag" != "OK" ]; then
		return 1
	fi

	sessiontimeout="$_mins"
	upload_rate="$_up_rate"
	download_rate="$_down_rate"
	upload_quota="$_up_quota"
	download_quota="$_down_quota"
	quotas="$sessiontimeout $upload_rate $download_rate $upload_quota $download_quota"

	if [ -n "$_custom_str" ]; then
		binauth_custom="$_custom_str"
		encode_custom
	fi

	userinfo="$_log_label"
	auth_log
	return 0
}

auth_and_render() {
	if ! parse_and_auth "$1" "$2" "${3:-}"; then
		return 1
	fi
	if [ "${ndsstatus:-}" = "authenticated" ]; then
		"$UCODE_BIN" "$VOUCHER_UC" render-status success "${fas:-}" "$sessiontimeout" "${originurl:-}"
	else
		"$UCODE_BIN" "$VOUCHER_UC" render-status fail "${fas:-}" "${originurl:-}"
	fi
	exit 0
}

display_terms() {
	"$UCODE_BIN" "$VOUCHER_UC" render-status terms "${fas:-}"
	exit 0
}

check_authenticated() {
	if [ "${status:-}" = "authenticated" ]; then
		decode_originurl
		"$UCODE_BIN" "$VOUCHER_UC" render-status authenticated "${fas:-}" "${originurl:-}"
		exit 0
	fi
}

busy_page() {
	_fas_val="${fas:-}"
	"$UCODE_BIN" "$VOUCHER_UC" render-status busy "${_fas_val##*'fas='}"
	exit 0
}

landing_page() {
	decode_originurl
	if _check_out=$("$UCODE_BIN" "$VOUCHER_UC" check "${clientmac:-}" 2>/dev/null); then
		auth_and_render "$_check_out" "$title - landing" ""
	fi
	render_login_page "" ""
	exit 0
}

generate_splash_sequence() {
	decode_originurl

	# 1. Returning client auto-reauth by MAC (read-only check, no flash write)
	if _check_out=$("$UCODE_BIN" "$VOUCHER_UC" check "${clientmac:-}" 2>/dev/null); then
		auth_and_render "$_check_out" "$title - auto-reauth" ""
	fi

	# 2. Voucher submission from native GET form (/opennds_preauth/?fas=...&voucher=...)
	if [ -n "${voucher:-}" ] || [ "${submitted:-}" = "1" ]; then
		_voucher_clean=""
		if [ -n "${voucher:-}" ]; then
			htmlentitydecode "$voucher"
			_voucher_clean="$entitydecoded"
		fi

		if _redeem_out=$("$UCODE_BIN" "$VOUCHER_UC" redeem "$_voucher_clean" "${clientip:-}" "${clientmac:-}" 2>/dev/null); then
			auth_and_render "$_redeem_out" "$title - $_voucher_clean" "voucher=$_voucher_clean"
		fi

		case "$_redeem_out" in
			ERR\ *) _err_msg="${_redeem_out#ERR }" ;;
			*) _err_msg="Invalid voucher code" ;;
		esac
		render_login_page "$_err_msg" "$_voucher_clean"
		exit 0
	fi

	# 3. Initial captive portal load (with optional QR query voucher prefill)
	_prefill=""
	if [ -n "${cpi_query:-}" ]; then
		_prefill=$(printf '%s' "$cpi_query" | awk -F 'voucher%3d' '{printf "%s", $2}' | awk -F '%26' '{printf "%s", $1}')
	fi
	render_login_page "" "$_prefill"
	exit 0
}

#################################################
# Theme initialization (runs when sourced)      #
#################################################

sessiontimeout="0"
upload_rate="0"
download_rate="0"
upload_quota="0"
download_quota="0"
quotas="$sessiontimeout $upload_rate $download_rate $upload_quota $download_quota"

# Register custom GET form variables with libopennds.sh get_arguments()
fasvarlist="${fasvarlist:-} voucher submitted"
userinfo="$title"
