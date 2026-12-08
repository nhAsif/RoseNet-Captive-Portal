# RoseNet Access Portal

## Lightweight OpenWrt Wi-Fi Voucher System (`ucode` + OpenNDS `ThemeSpec` + `uhttpd`)

RoseNet Access Portal is a zero-daemon, low-flash voucher captive portal for OpenWrt 24.10+ routers. It replaces the legacy Go server with native OpenWrt **`ucode`** scripts, **OpenNDS `ThemeSpec` (Mode 3)**, **`custombinauth.sh`**, and OpenWrt's built-in **`uhttpd`** web server — eliminating always-running custom HTTP daemons and cutting backend flash usage to under 70 KB.

> [!IMPORTANT]
> **Requirements:** OpenWrt 24.10+ (or compatible OpenWrt/iStoreOS builds with `ucode`, `uhttpd`, and `opennds` v10+ on nftables/FW4). Legacy OpenWrt 21.02 or older (iptables/FW3) is not supported.

---

## Table of Contents

- [Features](#features)
- [System Architecture](#system-architecture)
- [Authentication Flow](#authentication-flow)
- [Repository & Router Layout](#repository--router-layout)
- [Installation & Deployment](#installation--deployment)
  - [Method 1: Using a Pre-built Release (Recommended)](#method-1-using-a-pre-built-release-recommended)
  - [Method 2: Deploying from Source](#method-2-deploying-from-source)
  - [Installer Options](#installer-options)
- [Usage](#usage)
  - [User Captive Portal](#user-captive-portal)
  - [Administrator Dashboard](#administrator-dashboard)
- [Configuration](#configuration)
- [Admin API Endpoints](#admin-api-endpoints)
- [Troubleshooting & Diagnostics](#troubleshooting--diagnostics)
- [Legacy Go Backend](#legacy-go-backend)
- [License](#license)

---

## Features

* **Architecture-Independent Backend (`ucode`)**: No cross-compiled Go binaries or multi-megabyte flash footprint; runs on any OpenWrt target (`aarch64`, `arm`, `mips`, `x86_64`, etc.).
* **Native OpenNDS `ThemeSpec` (Mode 3)**: Captive portal pages are served directly by OpenNDS (`:2050`) via `/etc/opennds/theme_rosenet.sh` using standard HTML GET forms (`/opennds_preauth/`) — reliable even on strict iOS CNA and Android CaptivePortalLogin webviews without client-side JavaScript.
* **Automatic Re-Authentication & `auth_restore`**: Returning clients are automatically recognized by MAC address, and active sessions survive OpenNDS restarts via OpenNDS's built-in `binauth_log.sh` `auth_restore` flow.
* **Quota & Duration Enforcement**: Enforces voucher duration (minutes), expiration timestamps, reusable/single-use rules, and optional `data_limit` (MB → OpenNDS `download_quota` in kB).
* **Flash-Safe Atomic Persistence**: Uses `flock` (with `mkdir` spinlock fallback) on `/tmp/rosenet.lock` and atomic write-then-rename updates on `/data/voucher.json` and `/data/settings.json`.
* **Zero-Daemon Admin Panel (`uhttpd`)**: Hosted as a secondary `uhttpd` instance on port `7891` using `uhttpd-mod-ucode` (with automatic CGI fallback when `uhttpd-mod-ucode` is unavailable), serving the React + Vite SPA from `/www/voucher/admin/`.
* **Hardened Admin Auth & Bounded Logs**: Random 16-byte session tokens stored in `tmpfs` (`/tmp/rosenet_sessions/`, 10-minute TTL), SHA-256 salted password hashing, and automatic log rotation at 64 KB in `/tmp/voucher.log`.
* **4 Built-in Captive Themes**: `default`, `modern`, `corporate`, and `music`, selectable live from the Admin Dashboard.

---

## System Architecture

1. **OpenNDS (`opennds` on `:2050`)**: Intercepts unauthenticated HTTP traffic and RFC 8910 CPD probes via nftables, running `/etc/opennds/theme_rosenet.sh` (`ThemeSpec` Mode 3).
2. **`ucode` Voucher Core (`/usr/libexec/rosenet/`)**:
   * `store.uc`: Shared locked JSON store, atomic writes, voucher validation, and tmpfs logging.
   * `voucher.uc`: CLI helper called by `theme_rosenet.sh` and `custombinauth.sh` (`check`, `redeem`, `theme-info`, `render`, `render-status`).
   * `admin_api.uc` + `admin.uc`: Admin REST API and static asset server (with `.gz` support) for `uhttpd`.
3. **Custom BinAuth Hook (`custombinauth.sh`)**: Installed to `/etc/opennds/custombinauth.sh` (and `/usr/lib/opennds/custombinauth.sh` for OpenNDS ≤ 10.3.x). Sourced by `binauth_log.sh` without short-circuiting `authlog.log`.
4. **Admin Frontend (`frontend-admin/` → `/www/voucher/admin/`)**: React + Vite SPA communicating over `/admin/*` on port `7891`.

---

## Authentication Flow

```mermaid
sequenceDiagram
    participant Client as Wi-Fi Client
    participant ONDS as OpenNDS :2050
    participant Lib as libopennds.sh
    participant Theme as theme_rosenet.sh
    participant UC as voucher.uc (ucode)
    participant BinAuth as binauth_log.sh + custombinauth.sh

    Client->>ONDS: HTTP request / CPD probe
    ONDS->>Lib: Invoke ThemeSpec (?fas=<b64>)
    Lib->>Theme: generate_splash_sequence()
    Theme->>UC: ucode voucher.uc check <mac>
    alt MAC has active unexpired voucher
        UC-->>Theme: OK <rem_mins> 0 0 0 <down_quota_kB>
        Theme->>Lib: auth_log (do_ndsctl auth)
        Lib->>ONDS: Grant access + render connected page
    else Needs voucher code
        UC-->>Theme: NONE
        Theme-->>Client: Themed HTML (<form action="/opennds_preauth/" method="get">)
        Client->>ONDS: Submit ?fas=<b64>&voucher=<code>
        ONDS->>Lib: Invoke ThemeSpec
        Lib->>Theme: generate_splash_sequence()
        Theme->>UC: ucode voucher.uc redeem <code> <ip> <mac>
        alt Invalid / used / expired voucher
            UC-->>Theme: ERR <reason>
            Theme-->>Client: Re-render theme with {{ERROR_MSG}}
        else Valid voucher
            UC-->>Theme: OK <dur_mins> 0 0 0 <down_quota_kB>
            Theme->>Lib: auth_log (do_ndsctl auth)
            ONDS->>BinAuth: ndsctl_auth (updates authlog.log for auth_restore)
            Theme-->>Client: Connected status page
        end
    end
```

---

## Repository & Router Layout

### Repository

```text
RoseNet-Captive-Portal/
├── backend-ucode/
│   ├── lib/
│   │   ├── store.uc             # JSON store, flock locking, atomic writes, validation
│   │   ├── voucher.uc           # CLI for ThemeSpec & custombinauth.sh
│   │   └── admin_api.uc         # Admin REST API & static gzipped asset handler
│   ├── cgi/
│   │   ├── admin.uc             # uhttpd-mod-ucode / CGI entrypoint
│   │   └── cgi-admin            # Plain CGI fallback wrapper
│   └── opennds/
│       ├── theme_rosenet.sh     # OpenNDS Mode 3 ThemeSpec script
│       └── custombinauth.sh     # BinAuth hook (sourced by binauth_log.sh)
├── frontend/
│   ├── admin.html               # Redirect stub to /admin/
│   ├── admin/                   # Compiled React SPA output (built from frontend-admin/)
│   └── themes/                  # default.html, modern.html, corporate.html, music.html
├── frontend-admin/              # React + Vite Admin Dashboard source
├── opennds/
│   └── opennds.conf             # Reference OpenNDS Mode 3 UCI configuration
└── scripts/
    └── install.sh               # OpenWrt 24.10+ / iStoreOS 25+ installer
```

### Router Filesystem (After Install)

| Path | Purpose |
|---|---|
| `/usr/libexec/rosenet/` | `store.uc`, `voucher.uc`, `admin_api.uc`, `admin.uc` |
| `/etc/opennds/theme_rosenet.sh` | OpenNDS `ThemeSpec` script |
| `/etc/opennds/custombinauth.sh` & `/usr/lib/opennds/custombinauth.sh` | OpenNDS `BinAuth` hook |
| `/etc/opennds/faskey` | Shared FAS key (`0600`) |
| `/www/voucher/` | Portal theme templates (`themes/`) and Admin SPA (`admin/`) |
| `/data/voucher.json` & `/data/settings.json` | Persistent voucher & settings store |
| `/tmp/rosenet_sessions/`, `/tmp/rosenet.lock`, `/tmp/voucher.log` | Ephemeral sessions, lock, and rotated log (`tmpfs`) |

---

## Installation & Deployment

### Method 1: Using a Pre-built Release (Recommended)

Releases are architecture-independent and include the pre-built Admin SPA.

1. **SSH into your OpenWrt router:**
   ```sh
   ssh root@<router-lan-ip>
   ```
2. **Download and extract the latest release:**
   ```sh
   wget https://github.com/nhAsif/RoseNet-Access-Portal/releases/latest/download/RoseNet-Portal.tar.gz
   tar -xzf RoseNet-Portal.tar.gz
   cd RoseNet-Portal
   ```
   *(A `.zip` archive `RoseNet-Portal.zip` is also published if you prefer `unzip`.)*
3. **Run the installer:**
   ```sh
   chmod +x scripts/install.sh
   sh scripts/install.sh
   ```

### Method 2: Deploying from Source

1. **Build the Admin Dashboard locally:**
   ```sh
   cd frontend-admin
   npm ci
   npm run build
   cd ..
   ```
   This emits the compiled SPA into `frontend/admin/`.
2. **Copy the required files to the router:**
   ```sh
   tar -czf rosenet.tar.gz backend-ucode frontend opennds scripts/install.sh
   scp rosenet.tar.gz root@<router-lan-ip>:/tmp/
   ```
3. **Extract and run `install.sh` on the router:**
   ```sh
   ssh root@<router-lan-ip>
   mkdir -p /tmp/rosenet && tar -xzf /tmp/rosenet.tar.gz -C /tmp/rosenet
   sh /tmp/rosenet/scripts/install.sh
   ```

### Installer Options

| Environment Variable | Example | Description |
|---|---|---|
| `LAN_IP` | `LAN_IP=192.168.1.1 sh scripts/install.sh` | Override automatic `network.lan.ipaddr` / `br-lan` IP detection. |
| `PRECOMPRESS_ASSETS` | `PRECOMPRESS_ASSETS=1 sh scripts/install.sh` | Generate `.gz` copies of admin `.js`/`.css` assets alongside originals. |
| `PRECOMPRESS_ASSETS=only` | `PRECOMPRESS_ASSETS=only sh scripts/install.sh` | Keep only `.gz` admin assets (saves flash on tight 8–16 MB targets). |

The installer automatically migrates from legacy Go installations (`/etc/init.d/voucher`, `/opt/voucher/voucher_server`, `/opt/voucher/faskey`), preserves existing `list trustedmac` entries in `/etc/config/opennds`, installs missing packages (`ucode`, `opennds`, `uhttpd`, and optional `uhttpd-mod-ucode`) via `apk` or `opkg`, configures `uhttpd.rosenet` on `:7891`, and enables/restarts `uhttpd` and `opennds`.

---

## Usage

### User Captive Portal

Unauthenticated clients joining the Wi-Fi network are intercepted by OpenNDS (`:2050`) and shown the active theme from `/www/voucher/themes/`. Submitting a valid voucher authenticates the client immediately for its configured duration and optional data quota. Returning clients with an active voucher on the same MAC address are re-authenticated automatically.

### Administrator Dashboard

Open `http://<router-lan-ip>:7891/admin/` from the LAN.

* **Default Password:** `rosepinepink` (change immediately in **Settings**).
* **Capabilities:**
  * Generate single or bulk vouchers with duration (minutes), price, optional data limit (MB), optional expiration date, and reusable flag.
  * View revenue, 6-month sales chart, voucher status breakdown, top plans, and `/24` subnet traffic breakdown.
  * Switch active portal theme (`default`, `modern`, `corporate`, `music`) and customize brand name and currency symbol.

---

## Configuration

OpenNDS configuration is written to `/etc/config/opennds` (with backup at `/etc/config/opennds.bak`):

* `option login_option_enabled '3'` — Enables `ThemeSpec` mode.
* `option themespec_path '/etc/opennds/theme_rosenet.sh'` — Points OpenNDS to RoseNet's splash generator.
* `option fas_secure_enabled '1'` and `option faskey '<sha256>'` — Secures FAS token hashing.
* `list users_to_router 'allow tcp port 7891'` — Allows LAN access to the password-protected `uhttpd` Admin UI on `:7891` (pre-authenticated internet access remains blocked).
* `list trustedmac '...'` — MAC addresses that bypass the captive portal entirely.

---

## Admin API Endpoints

Served by `uhttpd` on `:7891` via `/usr/libexec/rosenet/admin.uc`:

| Endpoint | Method | Auth | Description |
|---|---|---|---|
| `/admin/login` | `POST` | Public | Verify password and set `voucher-admin-session` `HttpOnly` cookie. |
| `/admin/logout` | `POST` | Public | Delete session token and expire cookie. |
| `/admin/stats` | `GET` | Session | Revenue, voucher status counts, 6-month sales, top plans, zone stats. |
| `/admin/vouchers` | `GET` | Session | List all vouchers (newest first). |
| `/admin/add` | `POST` | Session | Create a new voucher (auto-generates 8-hex code if omitted). |
| `/admin/delete` | `POST` | Session | Delete a voucher by `id`. |
| `/admin/settings` | `GET` | Session | Get `currency_symbol`, `brand_name`, and `active_theme`. |
| `/admin/update-settings` | `POST` | Session | Update `currency_symbol`, `brand_name`, or `active_theme`. |
| `/admin/change-password` | `POST` | Session | Verify `old_password` and save salted SHA-256 hash of `new_password`. |

---

## Troubleshooting & Diagnostics

```sh
# Check OpenNDS status, mode, and connected clients
ndsctl status
ndsctl json

# Inspect OpenNDS and uhttpd logs
logread | grep -E "opennds|uhttpd"

# Inspect RoseNet voucher/admin logs (bounded at 64 KB in tmpfs)
cat /tmp/voucher.log

# Test ucode voucher CLI directly
ucode /usr/libexec/rosenet/voucher.uc theme-info
ucode /usr/libexec/rosenet/voucher.uc check aa:bb:cc:dd:ee:ff
```

| Symptom | Cause | Fix |
|---|---|---|
| Admin UI `:7891` returns `Connection refused` | OpenNDS `ndsRTR` blocking port `7891` | Ensure `list users_to_router 'allow tcp port 7891'` is in `/etc/config/opennds` and restart `opennds`. |
| Portal page blank or shows `Bad or Missing ThemeSpec` | Missing/non-executable `/etc/opennds/theme_rosenet.sh` | Re-run `scripts/install.sh` or `chmod 755 /etc/opennds/theme_rosenet.sh`. |
| Reboot loses active client sessions | Stale `custombinauth.sh` calling `exit` or missing `authlog.log` | Verify `/usr/lib/opennds/custombinauth.sh` matches `backend-ucode/opennds/custombinauth.sh` and `option binauth` is unset. |

---

## Legacy Go Backend

The legacy Go backend source in `backend/` is retained for reference only and is no longer built or installed by `scripts/install.sh` or CI releases.

---

## License

Licensed under the [GNU General Public License v3](LICENSE).
