#!/usr/bin/env bash
# FanchmWrt：官方源码 stock 布局 + fwx 原生；共用预置/断言 + fwx 专项断言
set -euo pipefail
bash "$(dirname "$0")/../../../common/preset.sh" 192.168.30.1 native fanchmwrt
bash "$(dirname "$0")/../../../common/assert.sh" \
  CONFIG_TARGET_DEVICE_mediatek_filogic_DEVICE_xiaomi_mi-router-wr30u-stock \
  CONFIG_PACKAGE_kmod-mt7915e CONFIG_PACKAGE_kmod-nft-offload \
  CONFIG_PACKAGE_luci-theme-fanchmwrt \
  CONFIG_PACKAGE_luci-app-nikki CONFIG_PACKAGE_nikki CONFIG_PACKAGE_mihomo-meta \
  CONFIG_PACKAGE_adblock-fast CONFIG_PACKAGE_luci-app-adblock-fast \
  CONFIG_PACKAGE_luci-app-fwx-dashboard CONFIG_PACKAGE_luci-app-fwx-appfilter \
  CONFIG_PACKAGE_fwxd CONFIG_PACKAGE_kmod-fwx CONFIG_PACKAGE_kmod-shortcut-fe \
  CONFIG_PACKAGE_kmod-zram CONFIG_PACKAGE_zram-swap \
  CONFIG_PACKAGE_softflowd CONFIG_PACKAGE_iperf3
. "$(dirname "$0")/../../../common/lib.sh"
if is_on "$WITH_FEATURE"; then
  grep -qE '^CONFIG_PACKAGE_[A-Za-z0-9_-]*(fwx|fanchm)[A-Za-z0-9_-]*=y' .config || \
    { echo "ERROR: 没有 fwx/fanchm 包被选中" >&2; exit 1; }
fi
if grep -qE '^CONFIG_PACKAGE_(lib)?mosquitto' .config && grep -qE '^CONFIG_PACKAGE_(lib)?mosquitto[^=]*=y' .config; then
  echo "ERROR: mosquitto 不该被选中（fwxd 死依赖）" >&2; exit 1
fi
# fwx 仪表板“在线APP”卡片链接修正：上游将该链接
# 写死指向审计设置页（admin/fwx_internet_record/base_setting），点击即跳
# 设置；在线 APP 列表实际位于仪表板“正在访问”区，改为页内锚点定位。
# 上游修复后此修正自动跳过；找不到仪表板文件则报错停编，不静默放行。
DASH=$(find -L package -path '*fwx_dashboard/dashboard.htm' -print -quit)
[ -n "$DASH" ] || { echo "ERROR: 未找到 fwx 仪表板文件" >&2; exit 1; }
if grep -q 'fwx_internet_record/base_setting' "$DASH"; then
  sed -i "s|<%=url('admin/fwx_internet_record/base_setting')%>|#active-app-card|g; s|admin/fwx_internet_record/base_setting|#active-app-card|g" "$DASH"
  grep -q 'href="#active-app-card"' "$DASH" && ! grep -q "url('#active-app-card')" "$DASH" || \
    { echo "ERROR: 在线APP 链接修正未生效" >&2; exit 1; }
  echo "fwx 在线APP 链接已修正: $DASH"
else
  echo "fwx 在线APP 链接无需修正（上游可能已修复）: $DASH"
fi
# fwx 应用中心版本回退：云端尚未为 25.12.7 上架资源，
# 按 25.12.6 查询应用列表与下载路径，否则页面报无可用应用。
# 上游云端补齐 25.12.7 资源后删除本段；找不到文件或锚点则报错停编。
APPC=$(find -L package -path '*controller/fwx_app_center.lua' -print -quit)
[ -n "$APPC" ] || { echo "ERROR: 未找到 fwx 应用中心文件" >&2; exit 1; }
if grep -q 'version == "25.12.7"' "$APPC"; then
  echo "fwx 应用中心版本回退已存在: $APPC"
elif grep -q 'return arch, version' "$APPC"; then
  sed -i 's|^\treturn arch, version$|\tif version == "25.12.7" then version = "25.12.6" end -- cloud lacks 25.12.7 resources yet\n\treturn arch, version|' "$APPC"
  grep -q 'if version == "25.12.7" then version = "25.12.6" end' "$APPC" || \
    { echo "ERROR: 应用中心版本回退未生效" >&2; exit 1; }
  echo "fwx 应用中心版本回退已注入: $APPC"
else
  echo "ERROR: 应用中心缺 return arch, version 锚点" >&2; exit 1
fi
# 当前真机状态复现（testing）：界面/统计 overlay 整文件覆盖
# （仪表板锚点与列表、nlbwmon 统计控制器、终端排序、概览锚定与
# DHCP 区块顺序、主机名联动、规则脚本、混源与保留清单）。
# overlay 位于本目录 overlay/，路径与 rootfs 一一对应；个人配置
# （账号/密码/订阅/MAC）不在其中，刷机后以配置备份恢复。
OVL="$(dirname "$0")/overlay"
[ -d "$OVL" ] || { echo "ERROR: 缺 overlay 目录 $OVL" >&2; exit 1; }
mkdir -p files
cp -a "$OVL"/. files/
for f in usr/lib/lua/luci/controller/fwx_dashboard.lua \
         usr/lib/lua/luci/view/fwx_dashboard/dashboard.htm \
         usr/lib/lua/luci/view/user/user_status.htm \
         www/luci-static/resources/view/status/include/30_network_ac.js \
         www/luci-static/resources/view/status/include/40_dhcp.js \
         www/luci-static/resources/view/status/include/65_dhcp.js \
         www/luci-static/resources/view/nlbw/display.js \
         root/update-rule-providers.sh etc/config/nlbwmon \
         etc/config/softflowd etc/sysupgrade.conf etc/hostnames.json \
         etc/sysctl.d/99-nlbwmon.conf etc/nikki/mixin.yaml \
         etc/nftables.d/15-block-quic.nft.example; do
  [ -s "files/$f" ] || { echo "ERROR: overlay 缺 files/$f" >&2; exit 1; }
done
chmod 755 files/root/update-rule-providers.sh
if grep -rq "url('#active-app-card')" files/usr/lib/lua/luci/view/fwx_dashboard/; then
  echo "ERROR: overlay 仪表板仍含坏锚点 url('#active-app-card')" >&2; exit 1
fi
grep -q 'href="#active-app-card"' files/usr/lib/lua/luci/view/fwx_dashboard/dashboard.htm \
  || { echo "ERROR: overlay 仪表板缺在线APP锚点" >&2; exit 1; }
# JS 语法校验（构建机有 node 时）
if command -v node >/dev/null; then
  for js in files/www/luci-static/resources/view/status/include/30_network_ac.js \
            files/www/luci-static/resources/view/status/include/65_dhcp.js; do
    node --check "$js" || { echo "ERROR: $js 语法错误" >&2; exit 1; }
  done
fi
echo "真机状态 overlay 已写入 files/"
echo "fwx 断言通过"
