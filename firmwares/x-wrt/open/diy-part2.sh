#!/usr/bin/env bash
# X-Wrt 保持自有风格：默认 IP 192.168.15.1 不改，用 X-Wrt 自带主题不覆盖
set -euo pipefail
bash "$(dirname "$0")/../../../common/preset.sh" 192.168.1.1 native x-wrt
bash "$(dirname "$0")/../../../common/assert.sh" \
  CONFIG_TARGET_DEVICE_mediatek_filogic_DEVICE_xiaomi_mi-router-wr30u-112m-nmbm \
  CONFIG_PACKAGE_kmod-natflow CONFIG_PACKAGE_luci-app-natflow-users \
  CONFIG_PACKAGE_luci-app-nikki CONFIG_PACKAGE_nikki CONFIG_PACKAGE_mihomo-meta \
  CONFIG_PACKAGE_adblock-fast CONFIG_PACKAGE_luci-app-adblock-fast \
  CONFIG_PACKAGE_luci-app-natflow CONFIG_PACKAGE_luci-app-wizard \
  CONFIG_PACKAGE_luci-mod-dashboard \
  CONFIG_PACKAGE_luci-theme-x-wrt
