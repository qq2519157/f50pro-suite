#!/usr/bin/env bash
# Install / update the "remembered uplink Wi-Fi profiles + auto-select" module on an F50 Pro (OpenWrt).
#
#   ./install.sh [user@]host          (default root@192.168.77.1)
#
# Copies the files/ tree verbatim to the router, enables the watchdog service, registers the
# LuCI page and (when the kit's F50V3 theme is present) files it under「Wi-Fi 与中继」.
# Existing /etc/config/f50pro-wifi-profiles is preserved.
set -euo pipefail

HOST="${1:-root@192.168.77.1}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$HERE/files"

SSH_OPTS=(-o StrictHostKeyChecking=accept-new -o ConnectTimeout=8)

echo "==> 目标：${HOST}"
for f in usr/libexec/rpcd/f50pro-wifi-profiles usr/libexec/f50pro-wifi-profiles-agent usr/libexec/f50pro-wifi-profiles-menu \
         etc/init.d/f50pro-wifi-profiles etc/config/f50pro-wifi-profiles \
         usr/share/rpcd/acl.d/luci-app-f50pro-wifi-profiles.json usr/share/luci/menu.d/luci-app-f50pro-wifi-profiles.json \
         www/luci-static/resources/view/network/wifi-profiles.js; do
  [ -f "$SRC/$f" ] || { echo "错误：缺少 $SRC/$f" >&2; exit 1; }
done

echo "==> [1/3] 建立目录并上传文件"
ssh "${SSH_OPTS[@]}" "$HOST" 'mkdir -p /usr/libexec/rpcd /etc/init.d /etc/config /usr/share/rpcd/acl.d /usr/share/luci/menu.d /www/luci-static/resources/view/network'
# Ship everything except the config file, which must never clobber a user's saved profiles.
tar -C "$SRC" -cf - --exclude='etc/config/f50pro-wifi-profiles' . | ssh "${SSH_OPTS[@]}" "$HOST" 'tar -C / -xf -'
if ! ssh "${SSH_OPTS[@]}" "$HOST" 'test -f /etc/config/f50pro-wifi-profiles'; then
  echo "==> 写入默认配置（不存在时）"
  scp -O -q "${SSH_OPTS[@]}" "$SRC/etc/config/f50pro-wifi-profiles" "$HOST:/etc/config/f50pro-wifi-profiles"
fi

echo "==> [2/3] 权限 / 语法检查 / 启动守护"
ssh "${SSH_OPTS[@]}" "$HOST" '
set -e
chmod 755 /usr/libexec/rpcd/f50pro-wifi-profiles /usr/libexec/f50pro-wifi-profiles-agent /usr/libexec/f50pro-wifi-profiles-menu /etc/init.d/f50pro-wifi-profiles
chmod 644 /etc/config/f50pro-wifi-profiles /usr/share/rpcd/acl.d/luci-app-f50pro-wifi-profiles.json /usr/share/luci/menu.d/luci-app-f50pro-wifi-profiles.json /www/luci-static/resources/view/network/wifi-profiles.js
if command -v ucode >/dev/null 2>&1; then /usr/libexec/rpcd/f50pro-wifi-profiles list >/dev/null && echo "ucode 语法 OK"; fi
sh -n /usr/libexec/f50pro-wifi-profiles-agent && echo "agent 语法 OK"
sh -n /usr/libexec/f50pro-wifi-profiles-menu && echo "menu 语法 OK"
/etc/init.d/f50pro-wifi-profiles enable
/etc/init.d/f50pro-wifi-profiles restart 2>/dev/null || /etc/init.d/f50pro-wifi-profiles start
/etc/init.d/rpcd reload 2>/dev/null || /etc/init.d/rpcd restart 2>/dev/null || true
/usr/libexec/f50pro-wifi-profiles-menu
rm -f /tmp/luci-indexcache 2>/dev/null || true
rm -rf /tmp/luci-modulecache 2>/dev/null || true
sync
'
echo "==> [3/3] 自检"
ssh "${SSH_OPTS[@]}" "$HOST" 'sleep 2; ubus -t 10 call f50pro-wifi-profiles status "{}" | head -c 900; echo'
echo ""
echo "✅ 安装完成：LuCI → Wi-Fi 与中继 → 已记忆 Wi-Fi（无 F50V3 主题时在「远程与服务」）；ubus 对象 f50pro-wifi-profiles；守护 /etc/init.d/f50pro-wifi-profiles（开机自启）"
