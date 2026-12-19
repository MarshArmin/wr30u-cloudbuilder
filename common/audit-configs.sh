#!/usr/bin/env bash
# 构建前静态审计（P1）：八套 config/source.env 一致性，只读不改。
# 在仓库根运行。关键配置缺失必须在编译前失败，而不是编到深处才爆
# （run #77 x-wrt-closed 缺 WARP_VERSION 等 6 行即此类）。
# 不强行统一不同上游不兼容的 Kconfig，只查业务定义层面的必需项。
set -uo pipefail

ROOT="${1:-.}"
fail=0
err() { echo "ERROR: $*" >&2; fail=1; }
warn() { echo "WARN: $*" >&2; }

# target|目录|驱动(closed/open)|期望布局
SETS="
immortalwrt-25.12-closed|firmwares/immortalwrt/25.12-closed|closed|stock
immortalwrt-24.10-closed|firmwares/immortalwrt/24.10-closed|closed|stock
fanchmwrt-closed|firmwares/fanchmwrt/closed|closed|stock
fanchmwrt-open|firmwares/fanchmwrt/open|open|stock
x-wrt-open|firmwares/x-wrt/open|open|112m-nmbm
x-wrt-closed|firmwares/x-wrt/closed|closed|stock
openwrt-open|firmwares/openwrt/open|open|stock
openwrt-closed|firmwares/openwrt/closed|closed|stock
"

# 闭源套必需符号（五套共性；24.10 内核 6.6 同样适用）
CLOSED_REQ="
CONFIG_PACKAGE_kmod-mt_wifi=y
CONFIG_PACKAGE_kmod-mediatek_hnat=y
CONFIG_PACKAGE_kmod-warp=y
CONFIG_WARP_VERSION=2
CONFIG_WARP_CHIPSET=\"mt7981\"
CONFIG_WED_HW_RRO_SUPPORT=y
"
# 移植闭源三套（fanchmwrt/x-wrt/openwrt closed）另需九个 MTK 关闭项，
# 缺了 defconfig 会启用 MT7981 无宏定义路径（run #43/#44 eeprom.c）。
MTK_OFF="
CONFIG_MTK_BAND_STEERING
CONFIG_MTK_DEFAULT_5G_PROFILE
CONFIG_MTK_MAC_REPEATER_SUPPORT
CONFIG_MTK_MULTI_PROFILE_SUPPORT
CONFIG_MTK_PCIE_ASPM_DYM_CTRL_SUPPORT
CONFIG_MTK_PRE_CAL_TRX_SET1_SUPPORT
CONFIG_MTK_PRE_CAL_TRX_SET2_SUPPORT
CONFIG_MTK_RLM_CAL_CACHE_SUPPORT
CONFIG_MTK_SNIFFER_RADIOTAP_SUPPORT
"

while IFS='|' read -r target dir driver layout; do
  [ -n "$target" ] || continue
  d="$ROOT/$dir"
  for f in source.env config diy-part1.sh diy-part2.sh; do
    [ -f "$d/$f" ] || err "$target 缺 $dir/$f"
  done
  [ -f "$d/config" ] || continue
  cfg="$d/config"

  # source.env 必需字段与布局一致（只 grep，不 source 执行）
  for k in SOURCE_REPO SOURCE_BRANCH LAYOUT STYLE; do
    grep -q "^$k=" "$d/source.env" || err "$target source.env 缺 $k"
  done
  grep -q "^LAYOUT=$layout\$" "$d/source.env" \
    || err "$target LAYOUT 与期望 $layout 不符"

  # 设备符号恰好一个且布局匹配
  n=$(grep -cE '^CONFIG_TARGET_DEVICE_.*wr30u.*=y' "$cfg" || true)
  [ "$n" -eq 1 ] || err "$target wr30u 设备选中数应为 1，实际 $n"
  grep -qE "wr30u-$layout.*=y" "$cfg" \
    || err "$target 设备符号布局不是 $layout"

  # 八套共性：initramfs + zram
  grep -q '^CONFIG_TARGET_ROOTFS_INITRAMFS=y' "$cfg" \
    || err "$target 缺 CONFIG_TARGET_ROOTFS_INITRAMFS=y"
  grep -q '^CONFIG_PACKAGE_kmod-zram=y' "$cfg" \
    || err "$target 缺 CONFIG_PACKAGE_kmod-zram=y"
  grep -q '^CONFIG_PACKAGE_zram-swap=y' "$cfg" \
    || err "$target 缺 CONFIG_PACKAGE_zram-swap=y"

  # 重复符号（同一 CONFIG_ 出现两次以上，defconfig 取值不可预测）
  dup=$(grep -oE '^CONFIG_[A-Za-z0-9_-]+' "$cfg" | sort | uniq -d)
  [ -z "$dup" ] || err "$target config 重复符号: $(echo "$dup" | tr '\n' ' ')"

  if [ "$driver" = closed ]; then
    for sym in $CLOSED_REQ; do
      grep -qF "$sym" "$cfg" || err "$target 闭源必需配置缺失: $sym"
    done
    grep -q '^CONFIG_PACKAGE_kmod-mt7915e=y' "$cfg" \
      && err "$target 闭源套不应选 kmod-mt7915e（mt76）"
    case "$target" in
      fanchmwrt-closed|x-wrt-closed|openwrt-closed)
        for sym in $MTK_OFF; do
          grep -q "^# $sym is not set" "$cfg" \
            || err "$target 移植闭源缺关闭项: # $sym is not set"
        done
        ;;
    esac
  else
    grep -q '^CONFIG_PACKAGE_kmod-mt_wifi=y' "$cfg" \
      && err "$target 开源套不应选 kmod-mt_wifi"
    # mt76 显式选中或由设备默认包带入（x-wrt-open 为后者），只提示
    grep -q '^CONFIG_PACKAGE_kmod-mt7915e=y' "$cfg" \
      || warn "$target 未显式选 kmod-mt7915e（靠设备默认包，manifest 步再验）"
  fi

  # fwx 仅 fanchmwrt 两套
  case "$target" in
    fanchmwrt-*)
      grep -q '^CONFIG_PACKAGE_fwxd=y' "$cfg" \
        || warn "$target config 未显式选 fwxd（diy-part1 追加，assert 步再验）"
      ;;
    *)
      grep -q '^CONFIG_PACKAGE_kmod-fwx=y' "$cfg" \
        && err "$target 非 fanchmwrt 不应选 kmod-fwx"
      ;;
  esac
  echo "audit $target ($driver/$layout) done"
done <<EOF
$SETS
EOF

[ "$fail" -eq 0 ] || { echo "audit-configs 失败" >&2; exit 1; }
echo "audit-configs 全部通过（八套）"
