#!/usr/bin/env bash
set -euo pipefail
bash "$(dirname "$0")/../../../common/preset.sh" 192.168.30.1 native bootstrap
bash "$(dirname "$0")/../../../common/assert.sh" \
  CONFIG_TARGET_DEVICE_mediatek_filogic_DEVICE_xiaomi_mi-router-wr30u-stock \
  CONFIG_PACKAGE_kmod-mt7915e CONFIG_PACKAGE_kmod-nft-offload \
  CONFIG_PACKAGE_luci-theme-bootstrap \
  CONFIG_PACKAGE_luci-app-nikki CONFIG_PACKAGE_nikki CONFIG_PACKAGE_mihomo-meta \
  CONFIG_PACKAGE_adblock-fast CONFIG_PACKAGE_luci-app-adblock-fast
