#!/usr/bin/env bash
# ==============================================================================
# Run F50 Pro 5G Network Optimizer from macOS / Linux / Git Bash over SSH
#
# Usage:
#   ./scripts/run-optimize-from-pc.sh                      # Apply to 192.168.77.1
#   ./scripts/run-optimize-from-pc.sh 192.168.77.1 --check # Read-only audit
#   ./scripts/run-optimize-from-pc.sh 192.168.77.1 --rollback
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
OPT_SCRIPT="$SCRIPT_DIR/f50pro-net-optimize.sh"

HOST="192.168.77.1"
ARGS=()

for arg in "$@"; do
  case "$arg" in
    --*) ARGS+=("$arg") ;;
    *)   HOST="$arg" ;;
  esac
done

if [ ! -f "$OPT_SCRIPT" ]; then
  echo "Error: missing $OPT_SCRIPT" >&2
  exit 1
fi

echo "==> Connecting to root@${HOST} ..."
echo "    (提示：首次连接输入 yes，随后输入你的 OpenWrt root 密码)"
ssh -o ConnectTimeout=8 "root@${HOST}" "sh -s -- ${ARGS[*]:-}" < "$OPT_SCRIPT"
