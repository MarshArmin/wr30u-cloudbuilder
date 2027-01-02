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
for s in wsdd2 etherwake ddns ksmbd miniupnpd fastnat ubihealthd bootcount gpio_switch led; do
  [ -x "/etc/init.d/$s" ] && "/etc/init.d/$s" disable 2>/dev/null
done
# 日志缓冲压至 128KB；硬件加速保持关闭（统计准确与内存余量优先，
# PPE/WED 计数异常见 testing 说明），fastnat 不启用转发。
uci set system.@system[0].log_size=128 2>/dev/null && uci commit system
[ -f /etc/config/fastnat ] && { uci set fastnat.global.enabled=0; uci commit fastnat; }
rm -f /etc/init.d/exam_authd.apk-new
# 概览页旧网络区块与新锚定版并存会重复，首次启动删除旧版
rm -f /www/luci-static/resources/view/status/include/30_network.js
# adblock-fast：功能域名白名单（误杀修复：拼多多提示、支付宝 SDK、
# 抖音播放/接口域名被广告规则拦截会导致页面无网络）与启用。
# 白名单存于 /etc/config/adblock-fast 的 allowed_domain，sysupgrade
# 保留清单已含该文件，刷机不丢。
if [ -f /etc/config/adblock-fast ]; then
  uci set adblock-fast.config.enabled=1
  for d in t-dsp.pinduoduo.com video-dsp.pddpic.com \
      baichuan-sdk.alicdn.com gma.alicdn.com ilce.alicdn.com \
      nbsdk-baichuan.alicdn.com proxy-mob-cld.alicdn.com unidesk.alicdn.com \
      search.ixigua.com search3-search.ixigua.com search5-search-hl.ixigua.com \
      search5-search.ixigua.com api5-normal-quic-lf.ixigua.com \
      gecko-hl.snssdk.com gecko-lq.snssdk.com open.snssdk.com \
      abtest-ch.snssdk.com; do
    uci -q get adblock-fast.config.allowed_domain | grep -qw "$d" || \
      uci add_list adblock-fast.config.allowed_domain="$d"
  done
  uci commit adblock-fast
fi
# Nikki 热重载：配置变更时不重启核心进程。真机已启用但尚未实测
# 热重载路径（待下次重启验证），如出现配置不生效先关此项排查。
if [ -f /etc/config/nikki ]; then
  uci set nikki.procd.fast_reload=1
  uci commit nikki
fi
[ -x /etc/init.d/nlbwmon ] && /etc/init.d/nlbwmon enable
[ -x /etc/init.d/softflowd ] && /etc/init.d/softflowd enable
exit 0
EOF
chmod +x files/etc/uci-defaults/98-wr30u-runtime
if [ "$THEME_NAME" = "fanchmwrt" ]; then
  # flow_offloading 显式写 0，不用 delete：删选项只是回到 fw4 默认，
  # 与 96 号最小版脚本的显式 0 互相抵消、状态不可查（2027-01-02
  # 最小版 v1 审计）；显式 0 与 HNAT 闭源加速口径一致且可断言。
  sed -i "/^exit 0\$/i uci -q set firewall.@defaults[0].flow_offloading='0'\nuci -q set firewall.@defaults[0].flow_offloading_hw='0'\nuci commit firewall 2>/dev/null" files/etc/uci-defaults/98-wr30u-runtime
fi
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
