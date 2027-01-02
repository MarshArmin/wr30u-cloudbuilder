#!/usr/bin/env bash
# FanchmWrt：官方源码 + 闭源移植 stock 布局 + fwx 原生；共用预置/断言 + fwx 专项断言
set -euo pipefail
COMMON="$(dirname "$0")/../../../common"
. "$COMMON/lib.sh"
bash "$COMMON/preset.sh" 192.168.30.1 native fanchmwrt
if ! is_on "$WITH_ACCEL"; then
  # 最小闭源（同 B 阶段）：apply-options 把 HNAT/WARP 写 =n 后，
  # mt_wifi 对二者是包级硬依赖，defconfig 会把 mt_wifi/conninfra
  # 及用户态件整体降为 =m（不进 rootfs）。要的是驱动在 rootfs 内、
  # 加速运行时禁用，故回选依赖与必需件 =y 后重跑 defconfig；
  # TurboACC/natflow 保持关闭，flow_offload 由下方 uci-defaults 关死。
  echo "最小闭源：回选闭源必需件为 =y 后重跑 defconfig"
  for s in CONFIG_PACKAGE_kmod-mediatek_hnat CONFIG_PACKAGE_kmod-warp \
           CONFIG_PACKAGE_kmod-mt_wifi CONFIG_PACKAGE_kmod-conninfra \
           CONFIG_PACKAGE_switch CONFIG_PACKAGE_mii_mgr CONFIG_PACKAGE_regs \
           CONFIG_PACKAGE_datconf CONFIG_PACKAGE_wifi-dats \
           CONFIG_PACKAGE_mtwifi-cfg-ucode CONFIG_PACKAGE_ucode-mod-datconf \
           CONFIG_PACKAGE_ucode-mod-l1parser CONFIG_PACKAGE_iwinfo-ucode; do
    set_sym "$s" y
  done
  for s in CONFIG_PACKAGE_luci-app-turboacc-mtk CONFIG_PACKAGE_kmod-natflow; do
    set_sym "$s" n
  done
  make defconfig
  mkdir -p files/usr/sbin
  cp "$COMMON/b-stage-diag.sh" files/usr/sbin/wr30u-diag
  chmod +x files/usr/sbin/wr30u-diag
  echo "最小闭源：已注入诊断脚本 wr30u-diag"
fi
bash "$(dirname "$0")/../../../common/assert.sh" \
  CONFIG_TARGET_DEVICE_mediatek_filogic_DEVICE_xiaomi_mi-router-wr30u-stock \
  CONFIG_PACKAGE_kmod-mt_wifi CONFIG_PACKAGE_kmod-mediatek_hnat CONFIG_PACKAGE_kmod-warp CONFIG_PACKAGE_luci-app-turboacc-mtk \
  CONFIG_PACKAGE_luci-theme-fanchmwrt \
  CONFIG_PACKAGE_luci-app-nikki CONFIG_PACKAGE_nikki CONFIG_PACKAGE_mihomo-meta \
  CONFIG_PACKAGE_adblock-fast CONFIG_PACKAGE_luci-app-adblock-fast \
  CONFIG_PACKAGE_luci-app-fwx-dashboard CONFIG_PACKAGE_luci-app-fwx-appfilter \
  CONFIG_PACKAGE_fwxd CONFIG_PACKAGE_kmod-fwx CONFIG_PACKAGE_kmod-shortcut-fe \
  CONFIG_PACKAGE_kmod-zram CONFIG_PACKAGE_zram-swap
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
if ! is_on "$WITH_FEATURE"; then
  # R1 feature 关：fwx/shortcut-fe 任何一件 =y 都算没关掉，直接失败
  if grep -qE '^CONFIG_PACKAGE_[A-Za-z0-9_-]*(fwx|shortcut-fe)[A-Za-z0-9_-]*=y' .config; then
    echo "ERROR: feature off 但 fwx/shortcut-fe 仍被选中:" >&2
    grep -E '^CONFIG_PACKAGE_[A-Za-z0-9_-]*(fwx|shortcut-fe)[A-Za-z0-9_-]*=y' .config >&2
    exit 1
  fi
  echo "feature off: fwx/shortcut-fe 已确认未选中，跳过仪表板修正"
else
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
echo "fwx 断言通过"
fi

# R1最小闭源: userspace闭包断言 + flow_offload运行时关死
for s in CONFIG_PACKAGE_kmod-conninfra CONFIG_PACKAGE_switch CONFIG_PACKAGE_mii_mgr CONFIG_PACKAGE_regs CONFIG_PACKAGE_datconf CONFIG_PACKAGE_wifi-dats CONFIG_PACKAGE_ucode-mod-datconf CONFIG_PACKAGE_ucode-mod-l1parser CONFIG_PACKAGE_iwinfo-ucode CONFIG_PACKAGE_mtwifi-cfg-ucode; do
  grep -q "^$s=y" .config || { echo "ERROR: R1 userspace缺 $s" >&2; exit 1; }
done
. "$(dirname "$0")/../../../common/lib.sh"
if ! is_on "$WITH_ACCEL"; then
  mkdir -p files/etc/uci-defaults
  cat > files/etc/uci-defaults/96-r1-no-extra-accel <<'EOF2'
#!/bin/sh
uci -q set turboacc.config.fastpath='disabled' && uci -q commit turboacc
if uci -q get firewall.@defaults[0] >/dev/null; then
  uci -q set firewall.@defaults[0].flow_offloading='0'
  uci -q set firewall.@defaults[0].flow_offloading_hw='0'
  uci -q commit firewall
fi
for s in turboacc natflow; do [ -x "/etc/init.d/$s" ] && "/etc/init.d/$s" disable 2>/dev/null; done
exit 0
EOF2
  chmod +x files/etc/uci-defaults/96-r1-no-extra-accel
fi
echo "R1闭包断言通过"
