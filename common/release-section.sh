#!/usr/bin/env bash
# 生成单套固件的 Release 数据，由 release-notes.sh 合并为三段：
# 本地补丁与改动/版本与关键组件、各固件近一个月更新项、合并文件表。
# 输入（环境变量）: FW_LABEL VERSION BRANCH LAYOUT STYLE REPO
#                   CL_TITLE CL_REPO WITH_FEATURE
# 发布产物为 release-out/<主文件> + <initramfs 临时启动镜像> + <前缀>.sha256sums；
# version.md/changelog.md/file.tsv/meta.tsv 仅供汇总，不进 Release。
# manifest 只在构建目录内提取版本信息，不发布；不生成 build.config。
set -euo pipefail

OUT=release-out
mkdir -p "$OUT"

# 更新内容只摘各固件不同的上游更新；相同的底座/Nikki 不重复贴
CL_TITLE="${CL_TITLE:-$FW_LABEL 上游}"
CL_REPO="${CL_REPO:-$REPO}"
case "$FW_LABEL" in fanchmwrt-*) IS_FANCHM=1 ;; *) IS_FANCHM=0 ;; esac
if [ "$IS_FANCHM" = "1" ] && [ "${WITH_FEATURE:-}" = "true" ]; then
  CL_TITLE="FanchmWrt 官方"; CL_REPO="https://github.com/fanchmwrt/fanchmwrt.git"
fi

# 主文件与 initramfs 临时启动镜像进 release-out，publish job 汇总上传
find openwrt/bin/targets -type f \( -name '*wr30u*sysupgrade*' -o -name '*wr30u*initramfs*' \) \
  -exec cp {} "$OUT/" \;

# 前缀与主文件同名（<固件>-wr30u-<布局>-<日期>），多套汇总进一个
# Release 时各套 sha256sums 不重名、一眼分清是哪套
SYSUPGRADE=$(find "$OUT" -maxdepth 1 -name '*wr30u*sysupgrade*' | head -1)
[ -n "$SYSUPGRADE" ] || { echo "ERROR: release-out 没有 sysupgrade 成品" >&2; exit 1; }
[ "$(find "$OUT" -maxdepth 1 -name '*wr30u*sysupgrade*' | wc -l)" -eq 1 ] || { echo "ERROR: release-out sysupgrade 不唯一" >&2; exit 1; }
INITRAMFS=$(find "$OUT" -maxdepth 1 -name '*wr30u*initramfs*' | head -1)
[ -n "$INITRAMFS" ] || { echo "ERROR: release-out 没有 initramfs 成品" >&2; exit 1; }
[ "$(find "$OUT" -maxdepth 1 -name '*wr30u*initramfs*' | wc -l)" -eq 1 ] || { echo "ERROR: release-out initramfs 不唯一" >&2; exit 1; }
[ "$(find openwrt/bin/targets -type f -name '*.manifest' ! -name 'Packages.manifest' ! -path '*/packages/*' | wc -l)" -eq 1 ] || { echo "ERROR: manifest 不唯一" >&2; exit 1; }
BASE=$(basename "$SYSUPGRADE" -sysupgrade.bin)
# sha256sums: 本套仅保留一个，同时校验主文件与 initramfs，下载后 sha256sum -c 验证
(cd "$OUT" && sha256sum "$BASE-sysupgrade.bin" "$(basename "$INITRAMFS")" > "$BASE.sha256sums")

BASE_SHA=$(git -C openwrt rev-parse --short=7 HEAD 2>/dev/null || echo unknown)
BASE_DATE=$(git -C openwrt log -1 --format=%cs 2>/dev/null || echo unknown)
BASE_MSG=$(git -C openwrt log -1 --format=%s 2>/dev/null | tr '|`' '/' || true)

# 上游确切版本：优先 .config 的 CONFIG_VERSION_*，否则取
# include/version.mk 的默认值。滚动分支即 25.12-SNAPSHOT / SNAPSHOT，
# 不把分支名冒充正式小版本；分支与提交一并列明。
config_value() {
  sed -n "s/^CONFIG_$1=\"\(.*\)\"$/\1/p" openwrt/.config 2>/dev/null | head -1
}
version_mk_default() {
  sed -n "s/^$1:=\$(if \$($1),\$($1),\(.*\))$/\1/p" \
    openwrt/include/version.mk 2>/dev/null | head -1
}
DISTRO_DIST=$(config_value VERSION_DIST)
[ -n "$DISTRO_DIST" ] || DISTRO_DIST=$(version_mk_default VERSION_DIST)
DISTRO_VERSION=$(config_value VERSION_NUMBER)
[ -n "$DISTRO_VERSION" ] || DISTRO_VERSION=$(version_mk_default VERSION_NUMBER)
DISTRO_CODE=$(config_value VERSION_CODE)
[ -n "$DISTRO_CODE" ] || DISTRO_CODE=$(version_mk_default VERSION_CODE)
case "$DISTRO_CODE" in ''|*'$'*) DISTRO_CODE="$BASE_SHA" ;; esac
[ -n "$DISTRO_DIST" ] || DISTRO_DIST="$FW_LABEL"
case "$FW_LABEL:$DISTRO_DIST" in
  fanchmwrt-*:OpenWrt) DISTRO_DIST="FanchmWrt" ;;
  x-wrt-*:OpenWrt) DISTRO_DIST="X-Wrt" ;;
esac
[ -n "$DISTRO_VERSION" ] || DISTRO_VERSION="unknown"
CLOSED_BASE=""
[ -f openwrt/.wr30u-closed-base ] && CLOSED_BASE=$(cat openwrt/.wr30u-closed-base)

MANIFEST=$(find openwrt/bin/targets -type f -name '*.manifest' ! -name 'Packages.manifest' ! -path '*/packages/*' | head -1)
pkg_version() {
  awk -v p="$1" '$1 == p && $2 == "-" { print $3; exit }' "$MANIFEST"
}
pkg_group() {
  local out="" p v
  for p in "$@"; do
    v=$(pkg_version "$p")
    [ -n "$v" ] || continue
    [ -n "$out" ] && out="$out；"
    out="$out$p $v"
  done
  printf '%s' "$out"
}
KERNEL_DRIVER=$(pkg_group kernel kmod-mt_wifi kmod-mediatek_hnat kmod-warp \
  luci-app-turboacc-mtk kmod-mt76-core kmod-mt7915e kmod-mac80211 \
  kmod-cfg80211 kmod-natflow luci-app-natflow fwxd kmod-fwx)
KEY_COMPONENTS=$(pkg_group luci-app-nikki nikki mihomo-meta yq luci-base \
  dnsmasq-full dnsmasq firewall4 nftables-json hostapd-common \
  wpad-openssl wpad-basic-mbedtls wpad-basic wpad libopenssl-conf \
  dropbear netifd procd libc)

printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
  "$FW_LABEL" "$VERSION" "$BRANCH" "$LAYOUT" "$STYLE" "$REPO" \
  "\`$BASE_SHA\` $BASE_DATE $BASE_MSG" \
  "$DISTRO_DIST $DISTRO_VERSION" "$CLOSED_BASE" > "$OUT/meta.tsv"

{
  echo "### $FW_LABEL"
  echo
  if [ -n "$CLOSED_BASE" ]; then
    echo "- 上游版本：$DISTRO_DIST $DISTRO_VERSION（$BRANCH@$BASE_SHA，$BASE_DATE；版本代码 $DISTRO_CODE；闭源栈移植自 chasey-dev $CLOSED_BASE）"
  else
    echo "- 上游版本：$DISTRO_DIST $DISTRO_VERSION（$BRANCH@$BASE_SHA，$BASE_DATE；版本代码 $DISTRO_CODE）"
  fi
  [ -n "$KERNEL_DRIVER" ] && echo "- 内核与驱动：$KERNEL_DRIVER"
  [ -n "$KEY_COMPONENTS" ] && echo "- 关键组件：$KEY_COMPONENTS"
  echo
} > "$OUT/version.md"

bash common/upstream-changelog.sh "$CL_TITLE" "$CL_REPO" > "$OUT/changelog.md" || true
printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$FW_LABEL" "$(basename "$SYSUPGRADE")" \
  "$(du -h "$SYSUPGRADE" | cut -f1)" "$(basename "$INITRAMFS")" \
  "$(du -h "$INITRAMFS" | cut -f1)" "$BASE.sha256sums" > "$OUT/file.tsv"
cat "$OUT/version.md" "$OUT/changelog.md" "$OUT/file.tsv"
