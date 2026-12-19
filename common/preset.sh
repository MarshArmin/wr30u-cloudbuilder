#!/usr/bin/env bash
# 共用预置：默认 IP + 各固件特色主题 + 首次启动运行时修正（源码根目录运行，defconfig 后）
# 用法: bash preset.sh [lan-ip] [theme-path|native] [theme-name]
#   theme-path 默认 /luci-static/argon（ImmortalWrt）
#   native = 不覆盖，用固件自带默认主题（X-Wrt/FanchmWrt/OpenWrt 官方）
set -euo pipefail
. "$(dirname "$0")/lib.sh"
is_on "$WITH_PRESET" || { echo "可选 preset: off（IP/主题/运行时修正用上游默认）"; exit 0; }
IP="${1:-192.168.30.1}"
THEME_PATH="${2:-/luci-static/argon}"
THEME_NAME="${3:-Argon}"
if [ "$IP" != "192.168.1.1" ]; then
  sed -i "s/192\.168\.1\.1/$IP/g; s/192\.168\.6\.1/$IP/g" package/base-files/files/bin/config_generate || true
fi
mkdir -p files/etc/uci-defaults
if [ "$THEME_PATH" != "native" ]; then
  cat > files/etc/uci-defaults/99-theme-default <<EOF
#!/bin/sh
uci set luci.themes.$THEME_NAME=$THEME_PATH
uci set luci.main.mediaurlbase=$THEME_PATH
uci commit luci
exit 0
EOF
  chmod +x files/etc/uci-defaults/99-theme-default
fi
# 首次启动运行时修正：
#   1. 关闭 WAN 的 IPv6 子接口：PPPoE 下 wan_6 反复 down/setup 死循环占满
#      CPU；独立 wan6（DHCPv6/前缀委派）不受影响。
#   2. zram 设为内存 50%、lz4（256MB 下 Nikki 内存偏紧，zram 只能随
#      固件构建、无法在线安装，见根 README）。
#   3. 关闭无 USB 条件下无实际用途的自启服务。
cat > files/etc/uci-defaults/98-wr30u-runtime <<'EOF'
#!/bin/sh
uci set network.wan.ipv6=0
uci -q get network.wan6 >/dev/null || uci set network.wan6=interface
uci set network.wan6.device='@wan'
uci set network.wan6.proto='dhcpv6'
uci set network.wan6.reqaddress='try'
uci set network.wan6.reqprefix='auto'
uci set network.wan6.norelease='1'
uci commit network
if uci -q get system.@system[0] >/dev/null; then
  uci set system.@system[0].zram_size_mb=128
  uci set system.@system[0].zram_comp_algo=lz4
  uci commit system
fi
for s in wsdd2 etherwake ddns ksmbd miniupnpd; do
  [ -x "/etc/init.d/$s" ] && "/etc/init.d/$s" disable 2>/dev/null
done
exit 0
EOF
chmod +x files/etc/uci-defaults/98-wr30u-runtime
# Nikki 版本查询缓存：LuCI Nikki 页每次打开都调
# luci.nikki version()，原实现 exec `mihomo -v`（UPX 核心解压约占 41MB）
# 在 256MB 内存下触发 OOM 杀掉正在运行的 mihomo。首次启动时把版本写入
# 缓存文件并把 version() 改为读缓存；升级核心后需同步 core_version。
cat > files/etc/uci-defaults/97-nikki-version-cache <<'EOF'
#!/bin/sh
F=/usr/share/rpcd/ucode/luci.nikki
[ -f "$F" ] || exit 0
mkdir -p /etc/nikki
if [ ! -s /etc/nikki/core_version ]; then
  mihomo -v 2>/dev/null | grep Mihomo | cut -d ' ' -f 3 > /etc/nikki/core_version || true
fi
if [ ! -s /etc/nikki/app_version ]; then
  if command -v apk >/dev/null; then
    apk list -I luci-app-nikki 2>/dev/null | cut -d ' ' -f 1 | cut -d '-' -f 4 > /etc/nikki/app_version || true
  elif command -v opkg >/dev/null; then
    opkg list-installed luci-app-nikki 2>/dev/null | cut -d ' ' -f 3 > /etc/nikki/app_version || true
  fi
fi
sed -i \
  -e "s#opkg list-installed luci-app-nikki | cut -d \" \" -f 3#cat /etc/nikki/app_version 2>/dev/null#" \
  -e "s#apk list -I luci-app-nikki | cut -d \" \" -f 1 | cut -d \"-\" -f 4#cat /etc/nikki/app_version 2>/dev/null#" \
  -e "s#mihomo -v | grep Mihomo | cut -d \" \" -f 3#cat /etc/nikki/core_version 2>/dev/null#" \
  "$F"
exit 0
EOF
chmod +x files/etc/uci-defaults/97-nikki-version-cache
echo "preset.sh 完成（IP=$IP，主题=$THEME_NAME/$THEME_PATH，运行时修正已写入）"
