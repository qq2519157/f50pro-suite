#!/usr/bin/env bash
set -euo pipefail

# 一键无损卸载 /www/f50/ 网页控制台（仅清理独立子目录，绝不影响原版 LuCI）

HOST="${1:-192.168.77.1}"
USER="${2:-root}"
SSH_OPTS=(-o StrictHostKeyChecking=accept-new -o ConnectTimeout=8)

echo "==> 正在从 ${USER}@${HOST} 移除 /www/f50/ ..."
ssh "${SSH_OPTS[@]}" "${USER}@${HOST}" 'rm -rf /www/f50 && echo "Removed /www/f50 cleanly."'
echo "✅ 已卸载完成，原版 LuCI (http://${HOST}/) 保持原样。"
