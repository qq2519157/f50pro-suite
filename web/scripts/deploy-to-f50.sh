#!/usr/bin/env bash
set -euo pipefail

# 一键将 F50 Pro 3D 网页控制台部署到路由器独立目录 /www/f50/
# 绝不修改或覆盖原版 LuCI (/www/index.html)，随时可通过 uninstall-from-f50.sh 无损卸载
# 可选参数：--optimize（部署后顺手运行 5G + OpenClash 避坑优化脚本，自动备份可回滚）

HOST="192.168.77.1"
USER="root"
RUN_OPTIMIZE=0
POS_ARGS=()
for arg in "$@"; do
  case "$arg" in
    --optimize|-o) RUN_OPTIMIZE=1 ;;
    *) POS_ARGS+=("$arg") ;;
  esac
done
if [[ "${#POS_ARGS[@]}" -ge 1 ]]; then HOST="${POS_ARGS[0]}"; fi
if [[ "${#POS_ARGS[@]}" -ge 2 ]]; then USER="${POS_ARGS[1]}"; fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WWW_DIR="$(cd "${SCRIPT_DIR}/../www" && pwd)"
OPT_SCRIPT="${SCRIPT_DIR}/../../scripts/f50pro-net-optimize.sh"

echo "==> 目标路由器：${USER}@${HOST}"
echo "==> 部署目录：/www/f50/（保留原版 LuCI 后台 http://${HOST}/ 不受影响）"

if [[ ! -f "${WWW_DIR}/index.html" ]]; then
  echo "错误：未找到 ${WWW_DIR}/index.html" >&2
  exit 1
fi

SSH_OPTS=(-o StrictHostKeyChecking=accept-new -o ConnectTimeout=8)

echo "==> [1/3] 正在检查路由器 /www 目录并创建 /www/f50/ ..."
ssh "${SSH_OPTS[@]}" "${USER}@${HOST}" 'test -d /www && mkdir -p /www/f50'

echo "==> [2/3] 正在上传静态网页文件（零外部依赖，单文件约 170 KB）..."
scp -O "${SSH_OPTS[@]}" \
  "${WWW_DIR}/index.html" \
  "${WWW_DIR}/manifest.json" \
  "${WWW_DIR}/icon.svg" \
  "${WWW_DIR}/apple-touch-icon.png" \
  "${USER}@${HOST}:/www/f50/" \
  2>/dev/null || scp "${SSH_OPTS[@]}" \
  "${WWW_DIR}/index.html" \
  "${WWW_DIR}/manifest.json" \
  "${WWW_DIR}/icon.svg" \
  "${WWW_DIR}/apple-touch-icon.png" \
  "${USER}@${HOST}:/www/f50/"

echo "==> [3/3] 正在校验文件权限与本机访问状态..."
ssh "${SSH_OPTS[@]}" "${USER}@${HOST}" 'chmod 644 /www/f50/index.html /www/f50/manifest.json /www/f50/icon.svg /www/f50/apple-touch-icon.png && ls -lh /www/f50/'

if [[ "$RUN_OPTIMIZE" -eq 1 ]]; then
  if [[ -f "$OPT_SCRIPT" ]]; then
    echo "==> [附加] 正在同步运行 5G 网络避坑优化（IPv6 封堵 / 双端 AAAA / 国内 DNS 与假节点钩子 / 清 openclash.change）..."
    ssh "${SSH_OPTS[@]}" "${USER}@${HOST}" 'sh -s' < "$OPT_SCRIPT"
  else
    echo "提示：未在仓库相对路径找到 scripts/f50pro-net-optimize.sh，已跳过自动优化（可在网页「网络与卡 → 5G 避坑体检」中一键修复）。"
  fi
fi

echo ""
echo "✅ 部署完成！"
echo "   • 新版 3D 网页控制台：http://${HOST}/f50/"
echo "   • 原版 LuCI 管理后台：http://${HOST}/ （原样保留）"
echo "   • iPhone 桌面图标：用 Safari 打开 http://${HOST}/f50/ → 点底部「分享」→「添加到主屏幕」"
if [[ "$RUN_OPTIMIZE" -eq 0 ]]; then
  echo "   • 5G 防坑自愈：打开网页「网络与卡 → 5G 避坑体检」一键修复，或加 --optimize 参数随部署执行"
fi
