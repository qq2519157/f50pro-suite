#!/bin/sh
# ==============================================================================
# 从电脑一键把 Surge 广告拦截模块部署到 F50 Pro（OpenClash / mihomo）
#
#   下载 blockAds.module（GitHub 直连不通时走 BLOCKADS_PROXY 代理）
#   → surge_rules_to_mihomo.py 转换成 mihomo classical 规则集
#   → 推送到路由器 /tmp/f50pro-blockads/（设备没有 sftp-server，用 ssh cat 推送）
#   → 远端执行 blockads.sh：临时 mihomo 预校验 → 安装 → 接线 → 重启 OpenClash → 实测
#
# 用法：
#   scripts/openclash-blockads/deploy.sh [user@host] [--check | --rollback | --no-restart] [--module=FILE]
#     user@host    默认 root@192.168.77.1（USB 直连）；经 Tailscale 时传 root@<F50 的 tailnet 地址>
#     --module=F   不下载，用本地 .module 文件（已有缓存时更快）
#     --check      只读体检（不下载、不改动）；--rollback 回滚；--no-restart 应用但不重启
#   环境变量：
#     BLOCKADS_PROXY=http://127.0.0.1:6152     下载 GitHub 走的代理（本地 Surge / clash 端口）
#     F50_SSH_OPTS="-o ConnectTimeout=15 ..."  额外 ssh 参数；SSH_ASKPASS 等照常生效
# ==============================================================================
set -eu

HOST="root@192.168.77.1"
MODULE_URL="https://raw.githubusercontent.com/fmz200/wool_scripts/refs/heads/main/Surge/module/blockAds.module"
MODULE_FILE=""
MODE_OPTS=""
SSH_OPTS="${F50_SSH_OPTS:-}"
SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)

if [ $# -gt 0 ]; then
  case "$1" in
    -*) ;;
    *) HOST="$1"; shift ;;
  esac
fi
for arg in "$@"; do
  case "$arg" in
    --module=*)    MODULE_FILE="${arg#--module=}" ;;
    --check|-c)    MODE_OPTS="$MODE_OPTS --check" ;;
    --rollback|-r) MODE_OPTS="$MODE_OPTS --rollback" ;;
    --apply|-a)    MODE_OPTS="$MODE_OPTS --apply" ;;
    --no-restart)  MODE_OPTS="$MODE_OPTS --no-restart" ;;
    --help|-h)     sed -n '2,17p' "$0"; exit 0 ;;
    *) printf '未知参数: %s（user@host / --check / --rollback / --no-restart / --module=FILE）\n' "$arg" >&2; exit 2 ;;
  esac
done

die() { printf '  [ERR]  %s\n' "$*" >&2; exit 1; }

ssh_f50() { ssh -o ConnectTimeout=15 -o StrictHostKeyChecking=accept-new $SSH_OPTS "$HOST" "$@"; }
push()    { ssh_f50 "cat > $2" < "$1"; }   # the device has no sftp-server, so plain scp fails

case "$MODE_OPTS" in
  *--check*|*--rollback*)
    printf '==> 只推送脚本到 %s\n' "$HOST"
    ssh_f50 'mkdir -p /tmp/f50pro-blockads'
    push "$SCRIPT_DIR/blockads.sh" /tmp/f50pro-blockads/blockads.sh
    push "$SCRIPT_DIR/surge_rules_to_mihomo.py" /tmp/f50pro-blockads/surge_rules_to_mihomo.py
    ssh_f50 "sh /tmp/f50pro-blockads/blockads.sh $MODE_OPTS"
    exit $?
    ;;
esac

TMP="$(mktemp -d "${TMPDIR:-/tmp}/f50pro-blockads.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

if [ -n "$MODULE_FILE" ]; then
  [ -f "$MODULE_FILE" ] || die "找不到模块文件 $MODULE_FILE"
  cp "$MODULE_FILE" "$TMP/blockAds.module"
else
  printf '==> 下载 Surge 模块%s\n' "${BLOCKADS_PROXY:+（代理 $BLOCKADS_PROXY）}"
  curl -fsSL -m 120 ${BLOCKADS_PROXY:+-x "$BLOCKADS_PROXY"} "$MODULE_URL" -o "$TMP/blockAds.module" \
    || die "下载失败：GitHub 直连不通时设置 BLOCKADS_PROXY=http://127.0.0.1:6152，或用 --module= 指定本地文件"
fi

printf '==> 转换 [Rule] -> mihomo classical 规则集\n'
python3 "$SCRIPT_DIR/surge_rules_to_mihomo.py" "$TMP/blockAds.module" -o "$TMP/blockAds.list" --source-url "$MODULE_URL"

printf '==> 推送到 %s 并执行\n' "$HOST"
ssh_f50 'mkdir -p /tmp/f50pro-blockads'
push "$SCRIPT_DIR/blockads.sh" /tmp/f50pro-blockads/blockads.sh
push "$SCRIPT_DIR/surge_rules_to_mihomo.py" /tmp/f50pro-blockads/surge_rules_to_mihomo.py
push "$TMP/blockAds.list" /tmp/f50pro-blockads/blockAds.list
ssh_f50 "sh /tmp/f50pro-blockads/blockads.sh --list=/tmp/f50pro-blockads/blockAds.list $MODE_OPTS"
