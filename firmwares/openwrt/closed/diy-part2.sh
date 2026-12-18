#!/usr/bin/env bash
set -euo pipefail
bash "$(dirname "$0")/../../../common/preset.sh" 192.168.30.1 native bootstrap
bash "$(dirname "$0")/../../../common/assert.sh" \
  CONFIG_TARGET_DEVICE_mediatek_filogic_DEVICE_xiaomi_mi-router-wr30u-stock \
  CONFIG_PACKAGE_kmod-mt_wifi CONFIG_PACKAGE_kmod-mediatek_hnat CONFIG_PACKAGE_kmod-warp CONFIG_PACKAGE_luci-app-turboacc-mtk \
  CONFIG_PACKAGE_luci-theme-bootstrap \
  CONFIG_PACKAGE_luci-app-nikki CONFIG_PACKAGE_nikki CONFIG_PACKAGE_mihomo-meta \
  CONFIG_PACKAGE_adblock-fast CONFIG_PACKAGE_luci-app-adblock-fast \
  CONFIG_PACKAGE_kmod-zram CONFIG_PACKAGE_zram-swap
