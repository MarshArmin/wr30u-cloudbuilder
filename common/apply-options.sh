#!/usr/bin/env bash
# 按开关改 .config（源码根、defconfig 前）。用法: apply-options.sh <firmware>
# 开关与默认值见 lib.sh；每项基于上游的改动都可关，关了恢复上游默认。
set -euo pipefail
. "$(dirname "$0")/lib.sh"
FW="${1:?usage: apply-options.sh <firmware>}"
[ -f .config ] || { echo "ERROR: 当前目录没有 .config" >&2; exit 1; }

# 精简：config 里显式关掉的包。关精简 = 删掉这些行，defconfig 按上游默认选；
# 下面各功能开关随后重写自己的符号，不受影响。
if is_on "$WITH_SLIM"; then
  echo "可选 slim: on"
else
  before=$(wc -l < .config)
  sed -i -E '/^CONFIG_PACKAGE_[A-Za-z0-9_-]+=n( |$)/d; /^# CONFIG_PACKAGE_[A-Za-z0-9_-]+ is not set$/d' .config
  echo "可选 slim: off（去掉 $((before - $(wc -l < .config))) 行显式关项）"
fi

# Nikki
apply_feature nikki "$(state_of "$WITH_NIKKI")" \
  luci-app-nikki nikki mihomo-meta luci-i18n-nikki-zh-cn yq

# 去广告（X-Wrt 的 dnsmasq-full 随此开关）
apply_feature adblock "$(state_of "$WITH_ADBLOCK")" \
  adblock-fast luci-app-adblock-fast luci-i18n-adblock-fast-zh-cn
if [ "$FW" = "x-wrt" ] && ! is_on "$WITH_ADBLOCK"; then
  sed -i '/^CONFIG_PACKAGE_dnsmasq-full=y$/d; /^# CONFIG_PACKAGE_dnsmasq is not set$/d' .config
  echo "可选 dnsmasq-full: off（随 adblock）"
fi

apply_feature nlbwmon "$(state_of "$WITH_NLBWMON")" \
  nlbwmon luci-app-nlbwmon luci-i18n-nlbwmon-zh-cn
apply_feature arpbind "$(state_of "$WITH_ARPBIND")" \
  luci-app-arpbind luci-i18n-arpbind-zh-cn
apply_feature wol "$(state_of "$WITH_WOL")" \
  luci-app-wol luci-i18n-wol-zh-cn etherwake
apply_feature zram "$(state_of "$WITH_ZRAM")" zram-swap kmod-zram
# 中文：关了把 config 里的 zh-cn / zh_Hans 全部写 =n
if is_on "$WITH_CHINESE"; then
  echo "可选 chinese: on"
else
  for s in $(grep -oE '^CONFIG_PACKAGE_[A-Za-z0-9_-]*zh-cn' .config | sort -u); do
    set_sym "$s" n
  done
  set_sym CONFIG_LUCI_LANG_zh_Hans n
  echo "可选 chinese: off"
fi

# 硬件加速：关了写 =n（HNAT/WARP/TurboACC/natflow/flow offload）
if is_on "$WITH_ACCEL"; then
  echo "可选 accel: on"
else
  # R1: HNAT/WARP 是 mt_wifi 包级硬依赖、nft-offload 是 firewall4 硬依赖，
  # 关 accel 只关额外加速应用，本体保留（B基线实测 HNAT/WARP 开启正常）
  apply_feature accel off \
    luci-app-turboacc-mtk luci-i18n-turboacc-mtk-zh-cn \
    kmod-natflow luci-app-natflow luci-app-natflow-users
fi

# 特色：fwx（fanchmwrt 官方原生）。关了不启用（diy-part1 跳过），符号写 =n
if [ "$FW" = "fanchmwrt" ] && ! is_on "$WITH_FEATURE"; then
  apply_feature feature off fwxd kmod-fwx kmod-shortcut-fe libfwx_common luci-theme-fanchmwrt
  for s in $(grep -oE '^CONFIG_PACKAGE_(luci-app-fwx|luci-i18n-fwx)-[A-Za-z0-9_-]+' .config | sort -u); do
    set_sym "$s" n
  done
else
  echo "可选 feature: $(state_of "$WITH_FEATURE")"
fi
echo "apply-options 完成 (fw=$FW)"
