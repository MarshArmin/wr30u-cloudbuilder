#!/usr/bin/env bash
set -euo pipefail
bash "$(dirname "$0")/../../../common/preset.sh" 192.168.1.1 native x-wrt
bash "$(dirname "$0")/../../../common/assert.sh" \
  CONFIG_TARGET_DEVICE_mediatek_filogic_DEVICE_xiaomi_mi-router-wr30u-stock \
  CONFIG_PACKAGE_kmod-mt_wifi CONFIG_PACKAGE_kmod-mediatek_hnat CONFIG_PACKAGE_kmod-warp CONFIG_PACKAGE_luci-app-turboacc-mtk \
  CONFIG_PACKAGE_kmod-natflow CONFIG_PACKAGE_luci-app-natflow CONFIG_PACKAGE_luci-theme-x-wrt \
  CONFIG_PACKAGE_luci-app-nikki CONFIG_PACKAGE_nikki CONFIG_PACKAGE_mihomo-meta \
  CONFIG_PACKAGE_adblock-fast CONFIG_PACKAGE_luci-app-adblock-fast \
  CONFIG_PACKAGE_kmod-zram CONFIG_PACKAGE_zram-swap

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
