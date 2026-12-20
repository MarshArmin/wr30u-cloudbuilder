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
find openwrt/bin/targets -type f \( -iname '*wr30u*sysupgrade*' -o -iname '*wr30u*initramfs*' \) \
  -exec cp {} "$OUT/" \;
SYSUPGRADE=$(find "$OUT" -maxdepth 1 -iname '*wr30u*sysupgrade*' | head -1)
[ -n "$SYSUPGRADE" ] || { echo "ERROR: release-out 没有 sysupgrade 成品" >&2; exit 1; }
mapfile -t INITRAMFS_FILES < <(find "$OUT" -maxdepth 1 -iname '*wr30u*initramfs*' | sort)
INITRAMFS_NAMES=""
for f in "${INITRAMFS_FILES[@]}"; do
  [ -n "$INITRAMFS_NAMES" ] && INITRAMFS_NAMES="$INITRAMFS_NAMES + "
  INITRAMFS_NAMES="$INITRAMFS_NAMES$(basename "$f")"
done
INITRAMFS_SIZE=$(du -ch "${INITRAMFS_FILES[@]}" | tail -1 | cut -f1)
BASE=$(basename "$SYSUPGRADE" -sysupgrade.bin)
# sha256sums: 本套仅保留一个，同时校验主文件与 initramfs，下载后 sha256sum -c 验证
(cd "$OUT" && sha256sum "$BASE-sysupgrade.bin" "${INITRAMFS_FILES[@]##*/}" > "$BASE.sha256sums")

# 统一验证（单一事实来源）：数量/双格式/布局/sha256，失败阻断发布
bash "$(dirname "$0")/verify-artifacts.sh" release-out "$OUT" "$LAYOUT" >/dev/null

BASE_SHA_FULL=$(git -C openwrt rev-parse HEAD 2>/dev/null || echo unknown)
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

MANIFEST=$(find openwrt/bin/targets -type f -iname '*.manifest' ! -iname 'Packages.manifest' ! -path '*/packages/*' | head -1)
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
  "$(du -h "$SYSUPGRADE" | cut -f1)" "$INITRAMFS_NAMES" \
  "$INITRAMFS_SIZE" "$BASE.sha256sums" > "$OUT/file.tsv"
# 构建质量报告（P1）：批次身份与校验依据，publish 补编校验用。
# 配置哈希覆盖本套 config/source.env/diy 与 common 脚本，任一变化即变。
CONFIG_HASH="${CONFIG_HASH_OVERRIDE:-unknown}"
python3 - "$OUT/$FW_LABEL-build-report.json" <<PYEOF
import hashlib, json, os, sys, time
out = os.path.dirname(sys.argv[1])
artifacts = []
for name in sorted(os.listdir(out)):
    lower=name.lower()
    if "wr30u" in lower and ("sysupgrade" in lower or "initramfs" in lower):
        data = open(os.path.join(out, name), "rb").read()
        artifacts.append({"name": name, "size": len(data), "sha256": hashlib.sha256(data).hexdigest()})
started = int(os.environ.get("BUILD_STARTED_EPOCH") or 0)
report = {
  "target": os.environ.get("FW_LABEL",""),
  "firmware": os.environ.get("FW_LABEL",""),
  "version": os.environ.get("VERSION",""),
  "layout": os.environ.get("LAYOUT",""),
  "style": os.environ.get("STYLE",""),
  "source_repo": os.environ.get("REPO",""),
  "source_repository": os.environ.get("REPO",""),
  "branch": os.environ.get("BRANCH",""),
  "source_branch": os.environ.get("BRANCH",""),
  "upstream_sha": "$BASE_SHA_FULL",
  "repo_sha": os.environ.get("GITHUB_SHA",""),
  "repository_sha": os.environ.get("GITHUB_SHA",""),
  "config_hash": "$CONFIG_HASH",
  "opts": os.environ.get("OPTS",""),
  "build_options": os.environ.get("OPTS",""),
  "closed_base": "$CLOSED_BASE",
  "closed_transplant_base": "$CLOSED_BASE",
  "sysupgrade": "$(basename "$SYSUPGRADE")",
  "initramfs": "$INITRAMFS_NAMES",
  "sha256sums": "$BASE.sha256sums",
  "artifacts": artifacts,
  "sha256": {a["name"]: a["sha256"] for a in artifacts},
  "cache_ccache_hit": os.environ.get("CCACHE_HIT",""),
  "cache_dl_hit": os.environ.get("DL_HIT",""),
  "cache_toolchain_hit": os.environ.get("TOOLCHAIN_HIT",""),
  "cache": {"ccache_hit": os.environ.get("CCACHE_HIT",""), "dl_hit": os.environ.get("DL_HIT",""), "toolchain_hit": os.environ.get("TOOLCHAIN_HIT","")},
  "build_duration_seconds": max(0, int(time.time()) - started) if started else None,
  "verification": "passed",
  "verify_result": "passed",
}
json.dump(report, open(sys.argv[1],"w"), ensure_ascii=False, indent=2)
PYEOF
cat "$OUT/version.md" "$OUT/changelog.md" "$OUT/file.tsv"
