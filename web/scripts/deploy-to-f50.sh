#!/usr/bin/env bash
set -euo pipefail

# 一键将 F50 Pro 3D 网页控制台部署到路由器独立目录 /www/f50/
# 绝不修改或覆盖原版 LuCI (/www/index.html)，随时可通过 uninstall-from-f50.sh 无损卸载

HOST="${1:-192.168.77.1}"
USER="${2:-root}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WWW_DIR="$(cd "${SCRIPT_DIR}/../www" && pwd)"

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

echo ""
echo "✅ 部署完成！"
echo "   • 新版 3D 网页控制台：http://${HOST}/f50/"
echo "   • 原版 LuCI 管理后台：http://${HOST}/ （原样保留）"
echo "   • iPhone 桌面图标：用 Safari 打开 http://${HOST}/f50/ → 点底部「分享」→「添加到主屏幕」"
