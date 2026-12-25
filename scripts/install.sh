#!/bin/sh
# F50Pro-Suite one-line installer / upgrader for macOS & Linux (POSIX sh)
# Supports Magpie-style GitHub mirror acceleration (--mirror / --proxy),
# 3-way fault-tolerant latest release detection, atomic swap to /www/f50/,
# and strictly preserves original LuCI (/www/index.html) and router backups
# (/root/f50pro-optimize-backup, /etc/config/*, /etc/openclash/*).
#
# Usage:
#   curl -fsSL https://raw.githubusercontent.com/yushu-ing/f50pro-suite/main/scripts/install.sh | sh
#   curl -fsSL https://ghfast.top/https://raw.githubusercontent.com/yushu-ing/f50pro-suite/main/scripts/install.sh | sh -s -- --mirror https://ghfast.top/
#   sh scripts/install.sh --host 192.168.77.1 --mirror https://ghfast.top/ --optimize

set -eu

REPO="yushu-ing/f50pro-suite"
DEFAULT_BRANCH="main"
ROUTER_HOST="${F50PRO_HOST:-192.168.77.1}"
ROUTER_USER="${F50PRO_USER:-root}"
MIRROR="${F50PRO_MIRROR:-${GITHUB_MIRROR:-}}"
PROXY="${F50PRO_PROXY:-}"
VERSION="${F50PRO_VERSION:-}"
RUN_OPTIMIZE=0
CHECK_ONLY=0
UNINSTALL=0
LOCAL_DIR=""

usage() {
  cat <<'EOF'
F50Pro-Suite Installer & Upgrader (Web Console -> Router /www/f50/)

Usage:
  install.sh [options]

Options:
  --host <ip>         Target OpenWrt router IP/hostname (default: 192.168.77.1)
  --user <name>       SSH username on router (default: root)
  --mirror <prefix>   GitHub acceleration mirror prefix (e.g. https://ghfast.top/)
  --proxy <url>       HTTP/HTTPS/SOCKS5 proxy for curl (e.g. http://127.0.0.1:7890)
  --version <tag>     Install a specific tag or branch (default: latest Release -> main)
  --local-dir <path>  Deploy from a local web/www directory instead of downloading
  --optimize          Also run 5G + OpenClash pitfall optimizer (auto-backup & rollback)
  --check-only        Resolve latest Release version and print URLs without SSH deploy
  --uninstall         Safely remove /www/f50/ (original LuCI & configs stay intact)
  -h, --help          Show this help message
EOF
}

say() {
  printf '%s\n' "$*"
}

err() {
  printf 'Error: %s\n' "$*" >&2
  exit 1
}

require_arg() {
  opt="$1"
  val="${2:-}"
  [ -n "$val" ] || err "Option $opt requires a value."
}

normalize_mirror() {
  raw="$1"
  # Trim leading/trailing ASCII whitespace
  raw="$(printf '%s' "$raw" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
  [ -n "$raw" ] || { printf ''; return 0; }

  # Reject whitespace and shell metacharacters
  case "$raw" in
    *[[:space:]]*|*\'*|*\"*|*\`*|*\$*|*\;*|*\|*|*\&*|*\<*|*\>*|*\\*)
      err "Invalid --mirror value: must not contain whitespace or shell metacharacters."
      ;;
  esac

  case "$raw" in
    http://*|https://*|HTTP://*|HTTPS://*) ;;
    *) raw="https://$raw" ;;
  esac

  # Strip accidentally pasted target GitHub URL tails (POSIX BSD + GNU sed compatible)
  raw="$(printf '%s' "$raw" | sed -E \
    -e 's|^([Hh][Tt][Tt][Pp][Ss]?://[^/]+(/[^[:space:]]*)?)/[Hh][Tt][Tt][Pp][Ss]?://[Gg][Ii][Tt][Hh][Uu][Bb]\.[Cc][Oo][Mm].*$|\1|' \
    -e 's|^([Hh][Tt][Tt][Pp][Ss]?://[^/]+(/[^[:space:]]*)?)/[Hh][Tt][Tt][Pp][Ss]?://[Rr][Aa][Ww]\.[Gg][Ii][Tt][Hh][Uu][Bb][Uu][Ss][Ee][Rr][Cc][Oo][Nn][Tt][Ee][Nn][Tt]\.[Cc][Oo][Mm].*$|\1|')"

  lower_raw="$(printf '%s' "$raw" | tr '[:upper:]' '[:lower:]')"
  case "$lower_raw" in
    http://github.com*|https://github.com*|http://raw.githubusercontent.com*|https://raw.githubusercontent.com*)
      err "Invalid --mirror value: leave --mirror empty for direct GitHub access."
      ;;
  esac

  # Basic host sanity check (must have a dot, localhost, or IPv6/port colon)
  host_part="$(printf '%s' "$lower_raw" | sed -E 's|^https?://([^/]+).*$|\1|')"
  case "$host_part" in
    *.*|localhost|localhost:*|*:* ) ;;
    *) err "Invalid --mirror host '$host_part' (example: https://ghfast.top/)." ;;
  esac

  case "$raw" in
    */) printf '%s' "$raw" ;;
    *) printf '%s/' "$raw" ;;
  esac
}

validate_proxy() {
  raw="$1"
  [ -n "$raw" ] || return 0
  case "$raw" in
    *[[:space:]]*|*\'*|*\"*|*\`*|*\$*|*\;*|*\|*|*\&*|*\<*|*\>*|*\\*)
      err "Invalid --proxy value: must not contain whitespace or shell metacharacters."
      ;;
  esac
  case "$raw" in
    http://*|https://*|socks5://*|socks5h://*|socks4://*) ;;
    *) err "Invalid --proxy URL '$raw' (expected http://, https://, or socks5://)." ;;
  esac
}

validate_host() {
  raw="$1"
  [ -n "$raw" ] || err "Router host cannot be empty."
  case "$raw" in
    *[!A-Za-z0-9.:\[\]-]*)
      err "Invalid --host '$raw'."
      ;;
  esac
}

validate_user() {
  raw="$1"
  [ -n "$raw" ] || err "SSH user cannot be empty."
  case "$raw" in
    *[!A-Za-z0-9._-]*)
      err "Invalid --user '$raw'."
      ;;
  esac
}

wrap_url() {
  url="$1"
  if [ -n "$MIRROR" ]; then
    case "$url" in
      https://github.com/*|https://raw.githubusercontent.com/*)
        printf '%s%s' "$MIRROR" "$url"
        return 0
        ;;
    esac
  fi
  printf '%s' "$url"
}

curl_fetch() {
  # Args: url output_path [extra_header]
  url="$1"
  out="$2"
  hdr="${3:-}"
  if [ -n "$PROXY" ]; then
    if [ -n "$hdr" ]; then
      curl -fsSL --connect-timeout 8 --max-time 30 --proxy "$PROXY" -H "$hdr" -o "$out" "$url"
    else
      curl -fsSL --connect-timeout 8 --max-time 30 --proxy "$PROXY" -o "$out" "$url"
    fi
  else
    if [ -n "$hdr" ]; then
      curl -fsSL --connect-timeout 8 --max-time 30 -H "$hdr" -o "$out" "$url"
    else
      curl -fsSL --connect-timeout 8 --max-time 30 -o "$out" "$url"
    fi
  fi
}

extract_tag_from_stream() {
  sed -nE 's|.*/releases/tag/([A-Za-z0-9._-]+).*|\1|p' | head -n 1
}

resolve_latest_version() {
  # 3-way Magpie-style fault-tolerant resolver:
  #   Path 1: Direct GitHub API (when no mirror)
  #   Path 2: Mirror-compatible github.com/<repo>/releases/latest redirect URL + body scan
  #   Path 3: Direct GitHub API metadata fallback (downloads still wrap with MIRROR)
  api_url="https://api.github.com/repos/${REPO}/releases/latest"
  latest_url="$(wrap_url "https://github.com/${REPO}/releases/latest")"
  tag=""
  tmp_probe="${TMP_DIR}/probe.out"

  # Path 1
  if [ -z "$MIRROR" ]; then
    if curl_fetch "$api_url" "$tmp_probe" "Accept: application/vnd.github+json" 2>/dev/null; then
      tag="$(sed -nE 's/.*"tag_name"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/p' "$tmp_probe" | head -n 1)"
    fi
  fi

  # Path 2
  if [ -z "$tag" ]; then
    eff_url=""
    if [ -n "$PROXY" ]; then
      eff_url="$(curl -fsSL --connect-timeout 8 --max-time 15 --proxy "$PROXY" -o "$tmp_probe" -w '%{url_effective}' "$latest_url" 2>/dev/null || true)"
    else
      eff_url="$(curl -fsSL --connect-timeout 8 --max-time 15 -o "$tmp_probe" -w '%{url_effective}' "$latest_url" 2>/dev/null || true)"
    fi
    if [ -n "$eff_url" ]; then
      tag="$(printf '%s\n' "$eff_url" | extract_tag_from_stream)"
    fi
    if [ -z "$tag" ] && [ -f "$tmp_probe" ]; then
      tag="$(head -c 65536 "$tmp_probe" | extract_tag_from_stream)"
    fi
  fi

  # Path 3
  if [ -z "$tag" ] && [ -n "$MIRROR" ]; then
    if curl_fetch "$api_url" "$tmp_probe" "Accept: application/vnd.github+json" 2>/dev/null; then
      tag="$(sed -nE 's/.*"tag_name"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/p' "$tmp_probe" | head -n 1)"
    fi
  fi

  printf '%s' "$tag"
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --host)
      require_arg "$1" "${2:-}"
      ROUTER_HOST="$2"
      shift 2
      ;;
    --host=*)
      ROUTER_HOST="${1#--host=}"
      require_arg "--host" "$ROUTER_HOST"
      shift
      ;;
    --user)
      require_arg "$1" "${2:-}"
      ROUTER_USER="$2"
      shift 2
      ;;
    --user=*)
      ROUTER_USER="${1#--user=}"
      require_arg "--user" "$ROUTER_USER"
      shift
      ;;
    --mirror)
      require_arg "$1" "${2:-}"
      MIRROR="$2"
      shift 2
      ;;
    --mirror=*)
      MIRROR="${1#--mirror=}"
      shift
      ;;
    --proxy)
      require_arg "$1" "${2:-}"
      PROXY="$2"
      shift 2
      ;;
    --proxy=*)
      PROXY="${1#--proxy=}"
      require_arg "--proxy" "$PROXY"
      shift
      ;;
    --version)
      require_arg "$1" "${2:-}"
      VERSION="$2"
      shift 2
      ;;
    --version=*)
      VERSION="${1#--version=}"
      require_arg "--version" "$VERSION"
      shift
      ;;
    --local-dir)
      require_arg "$1" "${2:-}"
      LOCAL_DIR="$2"
      shift 2
      ;;
    --local-dir=*)
      LOCAL_DIR="${1#--local-dir=}"
      require_arg "--local-dir" "$LOCAL_DIR"
      shift
      ;;
    --optimize|-o)
      RUN_OPTIMIZE=1
      shift
      ;;
    --check-only)
      CHECK_ONLY=1
      shift
      ;;
    --uninstall)
      UNINSTALL=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      err "Unknown option: $1 (run with --help for usage)"
      ;;
  esac
done

validate_host "$ROUTER_HOST"
validate_user "$ROUTER_USER"
MIRROR="$(normalize_mirror "$MIRROR")"
validate_proxy "$PROXY"

if [ "$UNINSTALL" -eq 1 ]; then
  say "==> Removing /www/f50/ on ${ROUTER_USER}@${ROUTER_HOST} (preserving LuCI and all router configs)..."
  ssh -o StrictHostKeyChecking=accept-new -o ConnectTimeout=8 "${ROUTER_USER}@${ROUTER_HOST}" 'rm -rf /www/f50'
  say "Done. Original LuCI at http://${ROUTER_HOST}/ and backups in /root/f50pro-optimize-backup remain intact."
  exit 0
fi

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/f50pro-install.XXXXXX")"
cleanup() {
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT INT TERM

if [ "$CHECK_ONLY" -eq 1 ]; then
  command -v curl >/dev/null 2>&1 || err "curl is required."
  resolved="$VERSION"
  if [ -z "$resolved" ]; then
    resolved="$(resolve_latest_version)"
  fi
  if [ -n "$resolved" ]; then
    say "Resolved release: ${resolved}"
    say "Release URL: $(wrap_url "https://github.com/${REPO}/releases/tag/${resolved}")"
    say "Web raw base: $(wrap_url "https://raw.githubusercontent.com/${REPO}/${resolved}/web/www/")"
  else
    say "No published GitHub Release found (or repo private/404); fallback ref: ${DEFAULT_BRANCH}"
    say "Web raw base: $(wrap_url "https://raw.githubusercontent.com/${REPO}/${DEFAULT_BRANCH}/web/www/")"
  fi
  exit 0
fi

STAGE_WWW="${TMP_DIR}/www"
mkdir -p "$STAGE_WWW"
OPT_LOCAL=""

if [ -n "$LOCAL_DIR" ]; then
  [ -f "${LOCAL_DIR}/index.html" ] || err "Missing ${LOCAL_DIR}/index.html"
  for f in index.html manifest.json icon.svg apple-touch-icon.png; do
    [ -f "${LOCAL_DIR}/${f}" ] || err "Missing ${LOCAL_DIR}/${f}"
    cp "${LOCAL_DIR}/${f}" "${STAGE_WWW}/${f}"
  done
  candidate_opt="${LOCAL_DIR}/../../scripts/f50pro-net-optimize.sh"
  if [ -f "$candidate_opt" ]; then
    OPT_LOCAL="$candidate_opt"
  fi
  say "==> Using local Web Console assets from: ${LOCAL_DIR}"
else
  command -v curl >/dev/null 2>&1 || err "curl is required to download F50Pro-Suite."
  REF="$VERSION"
  if [ -z "$REF" ]; then
    say "==> Checking latest release of ${REPO}${MIRROR:+ via ${MIRROR}} ..."
    REF="$(resolve_latest_version)"
    if [ -z "$REF" ]; then
      say "    No published Release tag resolved; falling back to '${DEFAULT_BRANCH}' branch."
      REF="$DEFAULT_BRANCH"
    else
      say "    Resolved latest release: ${REF}"
    fi
  fi

  # Try release bundle tarball first when using a version tag, then fall back to raw web/www files
  bundle_ok=0
  if [ "$REF" != "$DEFAULT_BRANCH" ] && command -v tar >/dev/null 2>&1; then
    tar_url="$(wrap_url "https://github.com/${REPO}/releases/download/${REF}/f50pro-web-${REF}.tar.gz")"
    if curl_fetch "$tar_url" "${TMP_DIR}/bundle.tar.gz" 2>/dev/null; then
      if tar -xzf "${TMP_DIR}/bundle.tar.gz" -C "$STAGE_WWW" 2>/dev/null && [ -f "${STAGE_WWW}/index.html" ]; then
        bundle_ok=1
        say "==> Downloaded release web bundle: ${tar_url}"
      fi
    fi
  fi

  if [ "$bundle_ok" -eq 0 ]; then
    raw_base="https://raw.githubusercontent.com/${REPO}/${REF}/web/www"
    say "==> Downloading Web Console assets (${REF})${MIRROR:+ via ${MIRROR}} ..."
    for f in index.html manifest.json icon.svg apple-touch-icon.png; do
      asset_url="$(wrap_url "${raw_base}/${f}")"
      curl_fetch "$asset_url" "${STAGE_WWW}/${f}" || err "Failed to download ${asset_url}"
    done
  fi

  if [ "$RUN_OPTIMIZE" -eq 1 ]; then
    opt_url="$(wrap_url "https://raw.githubusercontent.com/${REPO}/${REF}/scripts/f50pro-net-optimize.sh")"
    if curl_fetch "$opt_url" "${TMP_DIR}/f50pro-net-optimize.sh" 2>/dev/null; then
      OPT_LOCAL="${TMP_DIR}/f50pro-net-optimize.sh"
    fi
  fi
fi

# Verify downloaded index.html is real HTML (not a mirror error page)
if ! grep -qiE '<!doctype html|<html' "${STAGE_WWW}/index.html"; then
  err "Downloaded index.html failed integrity check (not valid HTML)."
fi

command -v ssh >/dev/null 2>&1 || err "OpenSSH client (ssh) is required."
command -v scp >/dev/null 2>&1 || err "OpenSSH client (scp) is required."

say "==> Target router: ${ROUTER_USER}@${ROUTER_HOST}"
say "==> Preserving original LuCI (/www/index.html) and backups (/root/f50pro-optimize-backup)."

say "==> [1/3] Preparing atomic staging directory /www/f50/.staging ..."
ssh -o StrictHostKeyChecking=accept-new -o ConnectTimeout=8 "${ROUTER_USER}@${ROUTER_HOST}" \
  'test -d /www && mkdir -p /www/f50/.staging && if [ -f /www/f50/index.html ]; then rm -rf /tmp/f50-www-prev && mkdir -p /tmp/f50-www-prev && cp -a /www/f50/index.html /www/f50/manifest.json /www/f50/icon.svg /www/f50/apple-touch-icon.png /tmp/f50-www-prev/ 2>/dev/null || true; fi'

say "==> [2/3] Uploading Web Console assets ..."
if ! scp -O -o StrictHostKeyChecking=accept-new -o ConnectTimeout=8 \
  "${STAGE_WWW}/index.html" \
  "${STAGE_WWW}/manifest.json" \
  "${STAGE_WWW}/icon.svg" \
  "${STAGE_WWW}/apple-touch-icon.png" \
  "${ROUTER_USER}@${ROUTER_HOST}:/www/f50/.staging/" 2>/dev/null; then
  scp -o StrictHostKeyChecking=accept-new -o ConnectTimeout=8 \
    "${STAGE_WWW}/index.html" \
    "${STAGE_WWW}/manifest.json" \
    "${STAGE_WWW}/icon.svg" \
    "${STAGE_WWW}/apple-touch-icon.png" \
    "${ROUTER_USER}@${ROUTER_HOST}:/www/f50/.staging/"
fi

say "==> [3/3] Activating upgraded /www/f50/ atomically ..."
ssh -o StrictHostKeyChecking=accept-new -o ConnectTimeout=8 "${ROUTER_USER}@${ROUTER_HOST}" \
  'for f in index.html manifest.json icon.svg apple-touch-icon.png; do chmod 644 "/www/f50/.staging/$f" && mv -f "/www/f50/.staging/$f" "/www/f50/$f"; done && rmdir /www/f50/.staging 2>/dev/null || true && ls -lh /www/f50/'

if [ "$RUN_OPTIMIZE" -eq 1 ]; then
  if [ -n "$OPT_LOCAL" ] && [ -f "$OPT_LOCAL" ]; then
    say "==> [Extra] Running 5G + OpenClash pitfall optimizer (existing /root/f50pro-optimize-backup preserved)..."
    ssh -o StrictHostKeyChecking=accept-new -o ConnectTimeout=8 "${ROUTER_USER}@${ROUTER_HOST}" 'sh -s' < "$OPT_LOCAL"
  else
    say "Note: f50pro-net-optimize.sh not available; you can run it anytime from Web Console -> Network -> 5G Audit."
  fi
fi

say ""
say "Upgrade / deployment complete!"
say "  - 3D Web Console : http://${ROUTER_HOST}/f50/"
say "  - Original LuCI  : http://${ROUTER_HOST}/ (untouched)"
say "  - Previous backup: /tmp/f50-www-prev (on router, until reboot)"
