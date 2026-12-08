#!/bin/sh

# RoseNet Captive Portal — OpenWrt 24.10+ Installer (ucode + OpenNDS ThemeSpec + uhttpd)
# Run this script ON the OpenWrt router after copying the repository/release files.
#
# Usage:
#   ./scripts/install.sh
#   LAN_IP=192.168.1.1 ./scripts/install.sh       # Override LAN IP detection
#   PRECOMPRESS_ASSETS=1 ./scripts/install.sh     # Pre-compress admin JS/CSS to .gz
#   PRECOMPRESS_ASSETS=only ./scripts/install.sh  # Keep only .gz JS/CSS (saves ~289 KB flash)

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
RELEASE_ROOT="$(dirname "$SCRIPT_DIR")"
UCODE_SRC="$RELEASE_ROOT/backend-ucode"

echo "========================================"
echo " RoseNet Voucher System — OpenNDS Setup"
echo "========================================"

# ── 0. Detect LAN IP ──────────────────────────────────────────────────────────
echo "Detecting LAN IP address..."
if [ -z "${LAN_IP:-}" ]; then
    LAN_IP="$(uci -q get network.lan.ipaddr 2>/dev/null || true)"
fi
if [ -z "${LAN_IP:-}" ]; then
    LAN_IP="$(ip -4 addr show br-lan 2>/dev/null | grep -oE 'inet [0-9.]+' | awk '{print $2}' | head -n1 || true)"
fi
LAN_IP="${LAN_IP%%/*}"
if [ -z "$LAN_IP" ]; then
    echo "Error: could not detect LAN IP address."
    echo "Set it manually: LAN_IP=<router-ip> ./scripts/install.sh"
    exit 1
fi
echo "Using LAN IP: $LAN_IP"

# ── Package Manager Helpers (OpenWrt 25+ apk / legacy opkg) ──────────────────
if command -v apk >/dev/null 2>&1; then
    PKG_MGR="apk"
elif command -v opkg >/dev/null 2>&1; then
    PKG_MGR="opkg"
else
    PKG_MGR=""
fi

PKG_UPDATED=0
pkg_update() {
    if [ "$PKG_UPDATED" -eq 1 ]; then
        return 0
    fi
    case "$PKG_MGR" in
        apk)  apk update ;;
        opkg) opkg update ;;
        *)    return 1 ;;
    esac
    PKG_UPDATED=1
}

pkg_install() {
    case "$PKG_MGR" in
        apk)  apk add "$@" ;;
        opkg) opkg install "$@" ;;
        *)    return 1 ;;
    esac
}

pkg_remove() {
    case "$PKG_MGR" in
        apk)  apk del "$@" ;;
        opkg) opkg remove "$@" ;;
        *)    return 1 ;;
    esac
}

# ── 1. Stop & remove legacy Go backend (if upgrading) ─────────────────────────
if [ -f /etc/init.d/voucher ]; then
    echo "Stopping and removing legacy Go voucher service..."
    /etc/init.d/voucher stop 2>/dev/null || true
    /etc/init.d/voucher disable 2>/dev/null || true
    rm -f /etc/init.d/voucher
fi
killall voucher_server 2>/dev/null || true

mkdir -p /etc/opennds
if [ -f /opt/voucher/faskey ] && [ -s /opt/voucher/faskey ] && [ ! -f /etc/opennds/faskey ]; then
    echo "Migrating existing FAS key from /opt/voucher/faskey..."
    cp /opt/voucher/faskey /etc/opennds/faskey
    chmod 600 /etc/opennds/faskey
fi
if [ -e /opt/voucher/voucher_server ]; then
    echo "Removing legacy Go binary /opt/voucher/voucher_server..."
    rm -f /opt/voucher/voucher_server
fi
rm -f /opt/voucher/faskey
rmdir /opt/voucher 2>/dev/null || true

# ── 2. Verify ucode, uhttpd, and OpenNDS ──────────────────────────────────────
echo "Checking ucode..."
if ! command -v ucode >/dev/null 2>&1; then
    if [ -z "$PKG_MGR" ]; then
        echo "Error: ucode not found and no package manager (apk/opkg) available."
        exit 1
    fi
    echo "ucode not found. Installing via ${PKG_MGR}..."
    pkg_update || true
    if ! pkg_install ucode || ! command -v ucode >/dev/null 2>&1; then
        echo "Error: failed to install ucode via ${PKG_MGR}."
        exit 1
    fi
fi
echo "ucode is present."

if [ -f /etc/init.d/nodogsplash ]; then
    echo "Removing NoDogSplash..."
    /etc/init.d/nodogsplash stop 2>/dev/null || true
    /etc/init.d/nodogsplash disable 2>/dev/null || true
    pkg_remove nodogsplash 2>/dev/null || true
    rm -f /etc/config/nodogsplash
    rm -rf /etc/nodogsplash
    echo "NoDogSplash removed."
fi

echo "Checking OpenNDS..."
if [ ! -f /etc/init.d/opennds ]; then
    if [ -z "$PKG_MGR" ]; then
        echo "Error: neither apk nor opkg package manager found."
        exit 1
    fi
    echo "OpenNDS not found. Installing via ${PKG_MGR}..."
    pkg_update
    if ! pkg_install opennds; then
        echo "Error: failed to install OpenNDS via ${PKG_MGR}."
        echo "Check your internet connection and ${PKG_MGR} feeds."
        exit 1
    fi
fi
echo "OpenNDS is present."

echo "Checking uhttpd..."
if [ ! -f /etc/init.d/uhttpd ]; then
    if [ -z "$PKG_MGR" ]; then
        echo "Error: uhttpd not found and no package manager available."
        exit 1
    fi
    echo "uhttpd not found. Installing via ${PKG_MGR}..."
    pkg_update
    if ! pkg_install uhttpd; then
        echo "Error: failed to install uhttpd via ${PKG_MGR}."
        exit 1
    fi
fi
if [ ! -f /usr/lib/uhttpd_ucode.so ] && [ -n "$PKG_MGR" ]; then
    echo "uhttpd-mod-ucode not found; attempting optional install via ${PKG_MGR}..."
    pkg_update >/dev/null 2>&1 || true
    pkg_install uhttpd-mod-ucode >/dev/null 2>&1 || true
fi

# ── 3. Validate source files & create runtime directories ─────────────────────
for req in \
    "$UCODE_SRC/lib/store.uc" \
    "$UCODE_SRC/lib/voucher.uc" \
    "$UCODE_SRC/lib/admin_api.uc" \
    "$UCODE_SRC/cgi/admin.uc" \
    "$UCODE_SRC/cgi/cgi-admin" \
    "$UCODE_SRC/opennds/theme_rosenet.sh" \
    "$UCODE_SRC/opennds/custombinauth.sh"
do
    if [ ! -f "$req" ]; then
        echo "Error: required file missing: $req"
        exit 1
    fi
done

echo "Creating directories..."
mkdir -p /usr/libexec/rosenet /etc/opennds /www/voucher /data /tmp/rosenet_sessions
chmod 700 /tmp/rosenet_sessions

# ── 4. Install ucode backend, ThemeSpec & custombinauth ───────────────────────
echo "Installing RoseNet ucode modules and OpenNDS hooks..."
cp "$UCODE_SRC/lib/store.uc" /usr/libexec/rosenet/store.uc
cp "$UCODE_SRC/lib/voucher.uc" /usr/libexec/rosenet/voucher.uc
cp "$UCODE_SRC/lib/admin_api.uc" /usr/libexec/rosenet/admin_api.uc
cp "$UCODE_SRC/cgi/admin.uc" /usr/libexec/rosenet/admin.uc
chmod 644 /usr/libexec/rosenet/store.uc /usr/libexec/rosenet/admin_api.uc
chmod 755 /usr/libexec/rosenet/voucher.uc /usr/libexec/rosenet/admin.uc

cp "$UCODE_SRC/opennds/theme_rosenet.sh" /etc/opennds/theme_rosenet.sh
cp "$UCODE_SRC/opennds/custombinauth.sh" /etc/opennds/custombinauth.sh
chmod 755 /etc/opennds/theme_rosenet.sh /etc/opennds/custombinauth.sh
# OpenNDS <= 10.3.x binauth_log.sh hardcodes /usr/lib/opennds/custombinauth.sh
if [ -d /usr/lib/opennds ]; then
    cp "$UCODE_SRC/opennds/custombinauth.sh" /usr/lib/opennds/custombinauth.sh
    chmod 755 /usr/lib/opennds/custombinauth.sh
fi

# ── 5. Copy frontend assets to /www/voucher ───────────────────────────────────
echo "Copying frontend assets to /www/voucher..."
rm -rf /www/voucher/themes /www/voucher/admin
rm -f /www/voucher/music.mp3
mkdir -p /www/voucher/themes

if [ -d "$RELEASE_ROOT/frontend/themes" ]; then
    cp "$RELEASE_ROOT/frontend/themes"/*.html /www/voucher/themes/ 2>/dev/null || true
fi
if [ -f "$RELEASE_ROOT/frontend/admin.html" ]; then
    cp "$RELEASE_ROOT/frontend/admin.html" /www/voucher/admin.html
    cp "$RELEASE_ROOT/frontend/admin.html" /www/voucher/index.html
fi
if [ -d "$RELEASE_ROOT/frontend/admin" ]; then
    mkdir -p /www/voucher/admin
    cp -r "$RELEASE_ROOT/frontend/admin"/* /www/voucher/admin/
fi

if [ "${PRECOMPRESS_ASSETS:-0}" != "0" ] && command -v gzip >/dev/null 2>&1 && [ -d /www/voucher/admin ]; then
    echo "Pre-compressing admin JS/CSS assets..."
    find /www/voucher/admin -type f \( -name '*.js' -o -name '*.css' \) | while IFS= read -r asset; do
        if [ ! -f "${asset}.gz" ]; then
            gzip -9 -c "$asset" > "${asset}.gz"
        fi
        if [ "${PRECOMPRESS_ASSETS}" = "only" ] || [ "${DROP_UNCOMPRESSED_ASSETS:-0}" = "1" ]; then
            if [ -s "${asset}.gz" ]; then
                rm -f "$asset"
            fi
        fi
    done
fi

if [ ! -f /www/voucher/admin/index.html ]; then
    echo "WARNING: /www/voucher/admin/index.html not found."
    echo "         Run 'cd frontend-admin && npm run build' before deploying if you need the Admin UI."
fi

# Cap existing /tmp/voucher.log at 64 KB to protect tmpfs on low-RAM routers
if [ -f /tmp/voucher.log ]; then
    _log_size="$(wc -c < /tmp/voucher.log 2>/dev/null || echo 0)"
    if [ "$_log_size" -ge 65536 ] 2>/dev/null; then
        tail -c 32768 /tmp/voucher.log > /tmp/voucher.log.tmp && mv /tmp/voucher.log.tmp /tmp/voucher.log
    fi
fi

# ── 6. Configure uhttpd for Admin UI & API on port 7891 ───────────────────────
echo "Configuring uhttpd (rosenet instance on :7891)..."
touch /etc/config/uhttpd
uci -q delete uhttpd.rosenet || true
uci set uhttpd.rosenet='uhttpd'
uci add_list uhttpd.rosenet.listen_http='0.0.0.0:7891'
uci set uhttpd.rosenet.home='/www/voucher'
uci set uhttpd.rosenet.index_page='index.html'
uci set uhttpd.rosenet.rfc1918_filter='0'

if [ -f /usr/lib/uhttpd_ucode.so ]; then
    UHTTPD_MODE="uhttpd-mod-ucode"
    uci add_list uhttpd.rosenet.ucode_prefix='/admin=/usr/libexec/rosenet/admin.uc'
    rm -f /www/voucher/cgi-bin/admin
    rmdir /www/voucher/cgi-bin 2>/dev/null || true
    ADMIN_URL="http://${LAN_IP}:7891/admin/"
else
    UHTTPD_MODE="cgi-fallback"
    mkdir -p /www/voucher/cgi-bin
    cp "$UCODE_SRC/cgi/cgi-admin" /www/voucher/cgi-bin/admin
    chmod 755 /www/voucher/cgi-bin/admin
    uci set uhttpd.rosenet.cgi_prefix='/cgi-bin'
    ADMIN_URL="http://${LAN_IP}:7891/cgi-bin/admin/"
    echo "WARNING: /usr/lib/uhttpd_ucode.so not found; using CGI fallback."
    echo "         Install uhttpd-mod-ucode for direct /admin/ routing."
fi

uci commit uhttpd
/etc/init.d/uhttpd enable
/etc/init.d/uhttpd restart
echo "uhttpd configured (${UHTTPD_MODE})."

# ── 7. Preserve or generate FAS key ───────────────────────────────────────────
FASKEY=""
if [ -f /etc/opennds/faskey ] && [ -s /etc/opennds/faskey ]; then
    FASKEY="$(tr -d ' \t\r\n' < /etc/opennds/faskey)"
    echo "Reusing existing FAS key from /etc/opennds/faskey."
fi
if [ -z "$FASKEY" ]; then
    EXISTING_UCI_KEY="$(uci -q get opennds.@opennds[0].faskey 2>/dev/null || true)"
    if [ -n "$EXISTING_UCI_KEY" ] && [ "$EXISTING_UCI_KEY" != "CHANGE_ME_TO_A_RANDOM_SHA256_HASH" ]; then
        FASKEY="$EXISTING_UCI_KEY"
        echo "Reusing existing FAS key from /etc/config/opennds."
    fi
fi
if [ -z "$FASKEY" ]; then
    FASKEY="$(head -c 32 /dev/urandom | sha256sum | cut -d' ' -f1)"
    echo "Generated new FAS key."
fi
printf '%s\n' "$FASKEY" > /etc/opennds/faskey
chmod 600 /etc/opennds/faskey

# ── 8. Write OpenNDS configuration ────────────────────────────────────────────
echo "Writing OpenNDS configuration..."
TRUSTED_MAC_LINES=""
if [ -f /etc/config/opennds ]; then
    cp /etc/config/opennds /etc/config/opennds.bak
    TRUSTED_MAC_LINES="$(grep -E '^[[:space:]]*list[[:space:]]+trustedmac[[:space:]]+' /etc/config/opennds || true)"
fi
if [ -z "$TRUSTED_MAC_LINES" ]; then
    TRUSTED_MAC_LINES="  list trustedmac 'ac:e0:10:81:1c:11'
  list trustedmac 'b8:c3:85:7f:68:44'
  list trustedmac 'd0:9c:7a:d6:5a:b8'
  list trustedmac '54:ab:3a:97:92:f8'"
fi

cat << EOF > /etc/config/opennds
config opennds
  option enabled '1'
  option auto_run '1'
  option fwhook_enabled '1'
  option debuglevel '1'

  # Network interface
  option gatewayinterface 'br-lan'
  option gatewayname 'RoseNet'
  option gatewayfqdn 'disable'
  option maxclients '250'
  option max_page_size '32768'

  # Portal mode: ThemeSpec (Mode 3)
  option login_option_enabled '3'
  option themespec_path '/etc/opennds/theme_rosenet.sh'
  option fas_secure_enabled '1'
  option faskey '${FASKEY}'

  # Timeouts
  option preauthidletimeout '30'
  option authidletimeout '120'
  option sessiontimeout '0'
  option checkinterval '15'

  # Custom BinAuth hook (sourced by /usr/lib/opennds/binauth_log.sh; preserves auth_restore)
  option custombinauth '/etc/opennds/custombinauth.sh'

  # Allow authenticated users full internet access
  list authenticated_users 'allow all'

  # Allow clients to reach essential router services and Admin UI (:7891 requires admin login)
  list users_to_router 'allow tcp port 22'
  list users_to_router 'allow tcp port 23'
  list users_to_router 'allow tcp port 53'
  list users_to_router 'allow udp port 53'
  list users_to_router 'allow udp port 67'
  list users_to_router 'allow tcp port 80'
  list users_to_router 'allow tcp port 7891'

  # Trusted MACs (bypass portal entirely)
${TRUSTED_MAC_LINES}
EOF

echo "OpenNDS configuration written."

# ── 9. Restart OpenNDS ────────────────────────────────────────────────────────
echo "Restarting OpenNDS..."
/etc/init.d/opennds enable
/etc/init.d/opennds restart
_nds_ok=0
for _i in 1 2 3 4 5 6 7 8 9 10 11 12; do
    if ndsctl status > /dev/null 2>&1; then
        _nds_ok=1
        break
    fi
    sleep 1
done

if [ "$_nds_ok" -eq 1 ]; then
    echo "OpenNDS is running."
else
    echo "WARNING: OpenNDS may not be running. Check: logread | grep opennds"
fi

echo ""
echo "========================================"
echo " Installation complete!"
echo "========================================"
echo " Admin panel: ${ADMIN_URL}"
echo " uhttpd mode: ${UHTTPD_MODE}"
echo " ThemeSpec:   /etc/opennds/theme_rosenet.sh"
echo " BinAuth:     /etc/opennds/custombinauth.sh"
echo " FAS key:     ${FASKEY}"
echo "========================================"
