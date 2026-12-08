#!/bin/sh
# RoseNet Captive Portal — OpenNDS Custom BinAuth Hook
# Installed to /etc/opennds/custombinauth.sh and referenced by:
#   option custombinauth '/etc/opennds/custombinauth.sh'
#
# IMPORTANT: /usr/lib/opennds/binauth_log.sh sources this file in its own shell.
# Never call `exit` and never write to stdout here — binauth_log.sh must
# continue after sourcing this script to update authlog.log, ndscids/<cidfile>,
# and emit the 5 quota values on stdout before exiting with $exitlevel.

# BinAuth Descriptors:
custombinauth_title="RoseNet"
custombinauth_description="RoseNet Voucher BinAuth Hook"

_rn_voucher_uc="${ROSENET_VOUCHER_UC:-/usr/libexec/rosenet/voucher.uc}"
_rn_ucode_bin="${ROSENET_UCODE_BIN:-ucode}"

_rn_apply_quotas() {
	set -f
	set -- $1
	set +f

	if [ "${1:-}" = "OK" ]; then
		session_length="${2:-0}"
		sessiontimeout="${2:-0}"
		upload_rate="${3:-0}"
		download_rate="${4:-0}"
		upload_quota="${5:-0}"
		download_quota="${6:-0}"
		exitlevel=0
	else
		exitlevel=1
	fi
}

_rn_method="${1:-${action:-}}"

case "$_rn_method" in
	auth_client)
		# Fallback if a client reaches /opennds_auth/ outside ThemeSpec.
		_rn_mac="${clientmac:-${client_mac:-${2:-}}}"
		if [ -z "$_rn_mac" ]; then
			exitlevel=1
		elif _rn_check_out=$("$_rn_ucode_bin" "$_rn_voucher_uc" check "$_rn_mac" 2>/dev/null); then
			_rn_apply_quotas "$_rn_check_out"
		else
			exitlevel=1
		fi
		;;
	ndsctl_auth)
		# Triggered by ThemeSpec auth_log -> do_ndsctl auth (or auth_restore).
		# Leave exitlevel=0 so binauth_log.sh logs the session and updates
		# authlog.log for auth_restore across OpenNDS restarts.
		:
		;;
	*)
		# client_auth, *_deauth, etc.: preserve default exitlevel (0).
		:
		;;
esac
