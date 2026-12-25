#!/usr/bin/env bash
set -euo pipefail

# 一键将 F50 Pro 3D 网页控制台部署/升级到路由器独立目录 /www/f50/
# 绝不修改或覆盖原版 LuCI (/www/index.html) 与 /root/f50pro-optimize-backup
# 支持本地部署与 Magpie 风格镜像加速拉取最新 Release（--from-release / --mirror / --proxy / --version）
# 可选参数：--optimize（部署后顺手运行 5G + OpenClash 避坑优化脚本，自动备份可回滚）

HOST="192.168.77.1"
USER="root"
RUN_OPTIMIZE=0
FROM_RELEASE=0
MIRROR="${F50PRO_MIRROR:-${GITHUB_MIRROR:-}}"
PROXY="${F50PRO_PROXY:-}"
VERSION="${F50PRO_VERSION:-}"
POS_ARGS=()

usage() {
  cat <<'EOF'
Usage:
  deploy-to-f50.sh [HOST] [USER] [options]

Options:
  --host <ip>        Target router IP (default: 192.168.77.1)
  --user <name>      SSH username (default: root)
  --from-release     Fetch latest GitHub Release instead of local web/www
  --mirror <prefix>  GitHub mirror prefix (e.g. https://ghfast.top/; implies --from-release)
  --proxy <url>      HTTP/HTTPS/SOCKS5 proxy for downloading release assets
  --version <tag>    Specific release tag or branch (implies --from-release)
  --optimize, -o     Also run 5G + OpenClash pitfall optimizer (preserves router backup)
  -h, --help         Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --host)
      [[ $# -ge 2 ]] || { echo "Error: --host requires a value" >&2; exit 1; }
      HOST="$2"; shift 2 ;;
    --host=*) HOST="${1#--host=}"; shift ;;
    --user)
      [[ $# -ge 2 ]] || { echo "Error: --user requires a value" >&2; exit 1; }
      USER="$2"; shift 2 ;;
    --user=*) USER="${1#--user=}"; shift ;;
    --mirror)
      [[ $# -ge 2 ]] || { echo "Error: --mirror requires a value" >&2; exit 1; }
      MIRROR="$2"; FROM_RELEASE=1; shift 2 ;;
    --mirror=*) MIRROR="${1#--mirror=}"; FROM_RELEASE=1; shift ;;
    --proxy)
      [[ $# -ge 2 ]] || { echo "Error: --proxy requires a value" >&2; exit 1; }
      PROXY="$2"; shift 2 ;;
    --proxy=*) PROXY="${1#--proxy=}"; shift ;;
    --version)
      [[ $# -ge 2 ]] || { echo "Error: --version requires a value" >&2; exit 1; }
      VERSION="$2"; FROM_RELEASE=1; shift 2 ;;
    --version=*) VERSION="${1#--version=}"; FROM_RELEASE=1; shift ;;
    --from-release) FROM_RELEASE=1; shift ;;
    --optimize|-o) RUN_OPTIMIZE=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) POS_ARGS+=("$1"); shift ;;
  esac
done

if [[ "${#POS_ARGS[@]}" -ge 1 ]]; then HOST="${POS_ARGS[0]}"; fi
if [[ "${#POS_ARGS[@]}" -ge 2 ]]; then USER="${POS_ARGS[1]}"; fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WWW_DIR="$(cd "${SCRIPT_DIR}/../www" && pwd)"
INSTALL_SH="${SCRIPT_DIR}/../../scripts/install.sh"

if [[ -f "$INSTALL_SH" ]]; then
  ARGS=(--host "$HOST" --user "$USER")
  if [[ "$FROM_RELEASE" -eq 0 ]]; then
    ARGS+=(--local-dir "$WWW_DIR")
  else
    [[ -n "$MIRROR" ]] && ARGS+=(--mirror "$MIRROR")
    [[ -n "$PROXY" ]] && ARGS+=(--proxy "$PROXY")
    [[ -n "$VERSION" ]] && ARGS+=(--version "$VERSION")
  fi
  [[ "$RUN_OPTIMIZE" -eq 1 ]] && ARGS+=(--optimize)
  exec sh "$INSTALL_SH" "${ARGS[@]}"
fi

# Standalone fallback when copied outside the monorepo
if [[ ! -f "${WWW_DIR}/index.html" ]]; then
  echo "错误：未找到 ${WWW_DIR}/index.html" >&2
  exit 1
fi

SSH_OPTS=(-o StrictHostKeyChecking=accept-new -o ConnectTimeout=8)
echo "==> 目标路由器：${USER}@${HOST}"
echo "==> 部署目录：/www/f50/（保留原版 LuCI 后台 http://${HOST}/ 与所有备份配置）"
ssh "${SSH_OPTS[@]}" "${USER}@${HOST}" 'test -d /www && mkdir -p /www/f50/.staging && if [ -f /www/f50/index.html ]; then rm -rf /tmp/f50-www-prev && mkdir -p /tmp/f50-www-prev && cp -a /www/f50/index.html /www/f50/manifest.json /www/f50/icon.svg /www/f50/apple-touch-icon.png /tmp/f50-www-prev/ 2>/dev/null || true; fi'
scp -O "${SSH_OPTS[@]}" \
  "${WWW_DIR}/index.html" "${WWW_DIR}/manifest.json" "${WWW_DIR}/icon.svg" "${WWW_DIR}/apple-touch-icon.png" \
  "${USER}@${HOST}:/www/f50/.staging/" 2>/dev/null || scp "${SSH_OPTS[@]}" \
  "${WWW_DIR}/index.html" "${WWW_DIR}/manifest.json" "${WWW_DIR}/icon.svg" "${WWW_DIR}/apple-touch-icon.png" \
  "${USER}@${HOST}:/www/f50/.staging/"
ssh "${SSH_OPTS[@]}" "${USER}@${HOST}" 'for f in index.html manifest.json icon.svg apple-touch-icon.png; do chmod 644 "/www/f50/.staging/$f" && mv -f "/www/f50/.staging/$f" "/www/f50/$f"; done && rmdir /www/f50/.staging 2>/dev/null || true && ls -lh /www/f50/'
echo "✅ 部署完成！http://${HOST}/f50/"
