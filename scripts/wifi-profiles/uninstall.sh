#!/usr/bin/env bash
# Remove the remembered-Wi-Fi module from the router. Keeps /etc/config/f50pro-wifi-profiles unless --purge.
set -euo pipefail
HOST="${1:-root@192.168.77.1}"
PURGE="${2:-}"
SSH_OPTS=(-o StrictHostKeyChecking=accept-new -o ConnectTimeout=8)
echo "==> 卸载：${HOST}"
ssh "${SSH_OPTS[@]}" "$HOST" '
/etc/init.d/f50pro-wifi-profiles stop 2>/dev/null || true
/etc/init.d/f50pro-wifi-profiles disable 2>/dev/null || true
/usr/libexec/f50pro-wifi-profiles-menu --revert 2>/dev/null || true
rm -f /etc/init.d/f50pro-wifi-profiles /usr/libexec/f50pro-wifi-profiles-agent /usr/libexec/f50pro-wifi-profiles-menu /usr/libexec/rpcd/f50pro-wifi-profiles \
      /usr/share/rpcd/acl.d/luci-app-f50pro-wifi-profiles.json /usr/share/luci/menu.d/luci-app-f50pro-wifi-profiles.json \
      /www/luci-static/resources/view/network/wifi-profiles.js /tmp/run/f50pro-wifi-profiles.* 2>/dev/null || true
rm -f /tmp/luci-indexcache 2>/dev/null || true; rm -rf /tmp/luci-modulecache 2>/dev/null || true
'
if [ "$PURGE" = "--purge" ]; then
  ssh "${SSH_OPTS[@]}" "$HOST" 'rm -f /etc/config/f50pro-wifi-profiles'
  echo "==> 已删除档案配置"
else
  echo "==> 已保留 /etc/config/f50pro-wifi-profiles（加 --purge 可一并删除）"
fi
echo "✅ 卸载完成"
