#!/usr/bin/env bash
# defconfig 后断言 .config（源码根）。用法: assert.sh <device-symbol> [symbol...]
# 开关符号按 lib.sh 的 WITH_* 断言：开了必须 =y，关了必须没选中。
set -euo pipefail
. "$(dirname "$0")/lib.sh"
fail=0
check_y()   { grep -q "^$1=y" .config || { echo "ERROR: $1 不是 =y" >&2; fail=1; }; }
check_off() { grep -q "^$1=y" .config && { echo "ERROR: $1 不该被选中" >&2; fail=1; }; true; }
# fwx 专用：=m 也算没关掉（最小版 v1 build.config 里 fwx 全 =m，
# 只查 =y 放行了整套 fwx/shortcut-fe 编译与内核 hook 补丁）。
check_off_m() { grep -qE "^$1=[ym]" .config && { echo "ERROR: $1 不该被选中（=m 亦失败）: $(grep -E "^$1=" .config)" >&2; fail=1; }; true; }
check_feature() { # <WITH_值> <symbol...>
  local v="$1"; shift
  local s; for s in "$@"; do
    if is_on "$v"; then check_y "$s"; else check_off "$s"; fi
  done
}
check_symbol() {
  case "$1" in
    CONFIG_PACKAGE_luci-app-nikki|CONFIG_PACKAGE_nikki|CONFIG_PACKAGE_mihomo-meta)
      check_feature "$WITH_NIKKI" "$1" ;;
    CONFIG_PACKAGE_adblock-fast|CONFIG_PACKAGE_luci-app-adblock-fast|CONFIG_PACKAGE_luci-app-adblock)
      check_feature "$WITH_ADBLOCK" "$1" ;;
    CONFIG_PACKAGE_kmod-mediatek_hnat|CONFIG_PACKAGE_kmod-warp|CONFIG_PACKAGE_luci-app-turboacc-mtk|CONFIG_PACKAGE_kmod-natflow|CONFIG_PACKAGE_luci-app-natflow|CONFIG_PACKAGE_luci-app-natflow-users|CONFIG_PACKAGE_kmod-nft-offload)
      is_on "$WITH_ACCEL" && check_y "$1" || true ;;
    CONFIG_PACKAGE_fwxd|CONFIG_PACKAGE_kmod-fwx|CONFIG_PACKAGE_kmod-shortcut-fe|CONFIG_PACKAGE_luci-app-fwx-*)
      if is_on "$WITH_FEATURE"; then check_y "$1"; else check_off_m "$1"; fi ;;
    CONFIG_PACKAGE_luci-theme-fanchmwrt)
      # 主题 =m 不进 rootfs（最小版用 bootstrap），只查 =y
      check_feature "$WITH_FEATURE" "$1" ;;
    *) check_y "$1" ;;
  esac
}
[ $# -ge 1 ] && check_y "$1" && shift
# 只许选中一个 wr30u 设备（防上游默认双设备 stock+112m 一起编）
n=$(grep -cE '^CONFIG_TARGET_DEVICE_.*wr30u.*=y' .config || true)
[ "$n" -eq 1 ] || { echo "ERROR: wr30u 设备选中数应为 1，实际 $n" >&2; grep -E '^CONFIG_TARGET_DEVICE_.*wr30u.*=y' .config >&2; fail=1; }
for s in "$@"; do check_symbol "$s"; done
check_feature "$WITH_NLBWMON" CONFIG_PACKAGE_nlbwmon
check_feature "$WITH_ARPBIND" CONFIG_PACKAGE_luci-app-arpbind
check_feature "$WITH_WOL" CONFIG_PACKAGE_luci-app-wol
# zram 内核模块无法在线安装（vermagic/结构体不匹配），
# 开关开启时 kmod-zram 与 zram-swap 必须同时编入，缺一即停编。
check_feature "$WITH_ZRAM" CONFIG_PACKAGE_zram-swap CONFIG_PACKAGE_kmod-zram
check_feature "$WITH_NIKKI" CONFIG_PACKAGE_yq
# 精简开着才查重复功能没被选中；关精简则按上游默认，不查
if is_on "$WITH_SLIM"; then
  for s in CONFIG_PACKAGE_luci-app-openclash CONFIG_PACKAGE_luci-app-passwall \
           CONFIG_PACKAGE_luci-app-passwall2 CONFIG_PACKAGE_luci-app-mosdns \
           CONFIG_PACKAGE_luci-app-smartdns CONFIG_PACKAGE_qosd \
           CONFIG_PACKAGE_urlfilterd CONFIG_PACKAGE_kmod-fwx-urlfilter \
           CONFIG_PACKAGE_tc-full; do check_off "$s"; done
fi
[ "$fail" -eq 0 ] || exit 1
echo "assert.sh 全部通过"
