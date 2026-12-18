#!/usr/bin/env bash
# shellcheck shell=bash
# 单一事实来源：全部可选改动的开关与默认值。
# workflow 输入、apply-options、ensure-packages、assert、diy、preset 共用本文件，
# 不在别处重复定义默认值。基于上游源码的每项改动对应一个开关：
#   菜单顺序：精简 / 预置 / 中文 / 加速 / fwx（仅 fanchmwrt）/ Nikki / zram /
#     去广告 / 统计 / 绑定 / 唤醒 / 编译缓存（不进固件）
#   with_feature 适用：仅 fanchmwrt=fwx
#   默认开：精简 / 预置 / 中文 / 加速 / fwx / Nikki / zram / 去广告 / 编译缓存
#   默认关：统计 / 绑定 / 唤醒
# zram 内核模块无法在线安装（vermagic 与结构体
# 不匹配），必须随固件构建；adblock-fast 轻量列表在 256MB 下可与 Nikki
# 共存，故两者默认开启。
WITH_SLIM="${WITH_SLIM:-true}"
WITH_NIKKI="${WITH_NIKKI:-true}"
WITH_PRESET="${WITH_PRESET:-true}"
WITH_CHINESE="${WITH_CHINESE:-true}"
WITH_ACCEL="${WITH_ACCEL:-true}"
WITH_FEATURE="${WITH_FEATURE:-true}"
WITH_CCACHE="${WITH_CCACHE:-true}"
WITH_ADBLOCK="${WITH_ADBLOCK:-true}"
WITH_NLBWMON="${WITH_NLBWMON:-false}"
WITH_ARPBIND="${WITH_ARPBIND:-false}"
WITH_WOL="${WITH_WOL:-false}"
WITH_ZRAM="${WITH_ZRAM:-true}"
export WITH_SLIM WITH_NIKKI WITH_PRESET WITH_CHINESE WITH_ACCEL WITH_FEATURE \
  WITH_CCACHE WITH_ADBLOCK WITH_NLBWMON WITH_ARPBIND WITH_WOL WITH_ZRAM

is_on() { [ "${1:-false}" = "true" ]; }
state_of() { if is_on "$1"; then echo on; else echo off; fi; }

# set_sym <CONFIG_...> <y|n>：.config 里该符号仅保留一行
set_sym() {
  local sym="$1" val="$2" tmp
  tmp=$(mktemp)
  awk -v s="$sym" '
    index($0, s "=") == 1 { next }
    index($0, "# " s "=") == 1 { next }
    index($0, "# " s " is not set") == 1 { next }
    { print }' .config > "$tmp"
  echo "${sym}=${val}" >> "$tmp"
  mv "$tmp" .config
}

# apply_feature <name> <on|off> <package...>
apply_feature() {
  local name="$1" state="$2"; shift 2
  local val=n; [ "$state" = on ] && val=y
  local s; for s in "$@"; do set_sym "CONFIG_PACKAGE_$s" "$val"; done
  echo "可选 $name: $state"
}

# Nikki 源码获取（各 diy-part1 共用，不再逐份复制克隆逻辑）
NIKKI_VERSION="v1.27.0"
fetch_nikki() {
  is_on "$WITH_NIKKI" || return 0
  [ -d package/nikki-feed ] && return 0
  git clone --depth 1 -b "$NIKKI_VERSION" \
    https://github.com/nikkinikki-org/OpenWrt-nikki.git package/nikki-feed
}
nikki_files() {
  is_on "$WITH_NIKKI" || return 0
  echo "package/nikki-feed/luci-app-nikki/Makefile" \
       "package/nikki-feed/nikki/Makefile" \
       "package/nikki-feed/mihomo-meta/Makefile"
}

# assert_files <path...>：缺任一文件即失败
assert_files() {
  local fail=0 p
  for p in "$@"; do
    [ -f "$p" ] || { echo "ERROR: 缺 $p" >&2; fail=1; }
  done
  [ "$fail" -eq 0 ]
}
