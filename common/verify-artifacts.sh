#!/usr/bin/env bash
# 产物验证单一事实来源（P0）：workflow Verify 步、release-section、
# publish 步共用本脚本，禁止在别处重复维护同一套断言。
#
# 用法:
#   verify-artifacts.sh build <bin/targets目录> <layout>
#       编译产物目录：sysupgrade 恰好 1、initramfs 1-2（双格式须
#       factory.ubi+kernel.bin 配对）、target manifest 恰好 1、
#       布局与 layout 一致、文件非空。stdout 输出 manifest 路径。
#   verify-artifacts.sh release-out <目录> <layout>
#       改名后的 release-out：同上但不查 manifest，另查 sha256sums
#       恰好 1 且 sha256sum -c 通过。stdout 输出 sha256sums 路径。
#   verify-artifacts.sh artifact <目录> <layout>
#       publish 下载的单套 artifact：与 release-out 相同校验。
set -euo pipefail

MODE="${1:?usage: verify-artifacts.sh <build|release-out|artifact> <dir> <layout>}"
DIR="${2:?missing dir}"
LAYOUT="${3:?missing layout}"
[ -d "$DIR" ] || { echo "ERROR: 目录不存在: $DIR" >&2; exit 1; }

# layout label -> 产物设备 token（与历史口径一致）
case "$LAYOUT" in
  mtkuboot-112m) LAYOUT_TOKEN=mtkuboot ;;
  *) LAYOUT_TOKEN="$LAYOUT" ;;
esac

fail() { echo "ERROR: $*" >&2; echo "::error::$*"; exit 1; }

mapfile -t SYSUPGRADES < <(find "$DIR" -type f -iname '*wr30u*sysupgrade*' | sort)
mapfile -t INITRAMFS < <(find "$DIR" -type f -iname '*wr30u*initramfs*' | sort)
echo "sysupgrade 产物: ${SYSUPGRADES[*]:-（无）}" >&2
echo "initramfs 产物: ${INITRAMFS[*]:-（无）}" >&2

[ "${#SYSUPGRADES[@]}" -eq 1 ] \
  || fail "wr30u sysupgrade 应恰好 1 个，实际 ${#SYSUPGRADES[@]}"
[ "${#INITRAMFS[@]}" -ge 1 ] && [ "${#INITRAMFS[@]}" -le 2 ] \
  || fail "wr30u initramfs 应 1-2 个，实际 ${#INITRAMFS[@]}"
if [ "${#INITRAMFS[@]}" -eq 2 ]; then
  case "${INITRAMFS[*]}" in
    *initramfs-factory.ubi*initramfs-kernel.bin*|*initramfs-kernel.bin*initramfs-factory.ubi*) ;;
    *) fail "两个 initramfs 不是 factory.ubi+kernel.bin 配对: ${INITRAMFS[*]}" ;;
  esac
fi

for img in "${SYSUPGRADES[0]}" "${INITRAMFS[@]}"; do
  [ -s "$img" ] || fail "产物为空文件: $img"
  lower=$(basename "$img" | tr '[:upper:]' '[:lower:]')
  case "$lower" in
    *wr30u-$LAYOUT_TOKEN-*|*wr30u-$LAYOUT_TOKEN.*|wr30u-immortalwrt-*-closed-b-experimental-*) ;;
    *) fail "产物布局与期望 $LAYOUT 不符: $img" ;;
  esac
done

# sysupgrade tar 结构断言：CONTROL/kernel/root 齐全、BOARD 与布局一致、
# kernel 为 FIT、root 为 squashfs，且不超 stock 分区容量
# （ubi_kernel 约 34MB、ubi 约 78MB，root 须给 rootfs_data 留空间）。
# 救援页直刷 sysupgrade 依赖 U-Boot 解析 tar 分写两分区，旧 U-Boot
# 不可靠，须先刷 initramfs-factory.ubi 再在系统中 sysupgrade（见 README）。
if tar tf "${SYSUPGRADES[0]}" >/dev/null 2>&1; then
  MEMBERS=$(tar tf "${SYSUPGRADES[0]}")
  for m in CONTROL kernel root; do
    echo "$MEMBERS" | grep -qE "(^|/)$m\$" || fail "sysupgrade tar 缺 $m: ${SYSUPGRADES[0]}"
  done
  CTRL=$(tar -xOf "${SYSUPGRADES[0]}" --wildcards '*/CONTROL' 2>/dev/null || tar -xOf "${SYSUPGRADES[0]}" CONTROL 2>/dev/null || true)
  echo "$CTRL" | grep -q "BOARD=.*wr30u-$LAYOUT_TOKEN" \
    || fail "sysupgrade CONTROL BOARD 与布局 $LAYOUT 不符: $CTRL"
  KSZ=$(tar -tvf "${SYSUPGRADES[0]}" | awk '$NF ~ /(^|\/)kernel$/ {print $3}')
  RSZ=$(tar -tvf "${SYSUPGRADES[0]}" | awk '$NF ~ /(^|\/)root$/ {print $3}')
  [ -n "$KSZ" ] && [ -n "$RSZ" ] || fail "sysupgrade tar kernel/root 大小读取失败"
  if [ "$LAYOUT" = "stock" ]; then
    [ "$KSZ" -lt 33554432 ] || fail "kernel $KSZ 超 ubi_kernel 分区容量"
    [ "$RSZ" -lt 73400320 ] || fail "root $RSZ 超 ubi 分区可用空间（须留 rootfs_data）"
  fi
  KHDR=$(tar -xOf "${SYSUPGRADES[0]}" --wildcards '*/kernel' 2>/dev/null | head -c 4 | od -An -tx1 | tr -d ' \n' || true)
  [ "$KHDR" = "d00dfeed" ] || fail "sysupgrade kernel 不是 FIT 镜像（magic=$KHDR）"
  RHDR=$(tar -xOf "${SYSUPGRADES[0]}" --wildcards '*/root' 2>/dev/null | head -c 4 | od -An -tx1 | tr -d ' \n' || true)
  [ "$RHDR" = "68737173" ] || fail "sysupgrade root 不是 squashfs（magic=$RHDR）"
  echo "sysupgrade tar 断言通过: kernel=$KSZ root=$RSZ" >&2
else
  echo "WARN: sysupgrade 非 tar 格式，跳过 tar 结构断言: ${SYSUPGRADES[0]}" >&2
fi

case "$MODE" in
  build)
    mapfile -t MANIFESTS < <(find "$DIR" -type f -iname '*.manifest' \
      ! -iname 'Packages.manifest' ! -path '*/packages/*' | sort)
    echo "manifest 产物: ${MANIFESTS[*]:-（无）}" >&2
    [ "${#MANIFESTS[@]}" -eq 1 ] \
      || fail "target manifest 应恰好 1 个，实际 ${#MANIFESTS[@]}"
    [ -s "${MANIFESTS[0]}" ] || fail "manifest 为空: ${MANIFESTS[0]}"
    echo "${MANIFESTS[0]}"
    ;;
  release-out|artifact)
    mapfile -t SUMS < <(find "$DIR" -maxdepth 1 -type f -iname '*.sha256sums' | sort)
    [ "${#SUMS[@]}" -eq 1 ] \
      || fail "sha256sums 应恰好 1 个，实际 ${#SUMS[@]}"
    # sha256sums 内为同目录文件名，必须在该目录内校验
    (cd "$DIR" && sha256sum -c "$(basename "${SUMS[0]}")") >&2 \
      || fail "sha256 校验失败: ${SUMS[0]}"
    echo "${SUMS[0]}"
    ;;
  *)
    fail "未知模式: $MODE"
    ;;
esac
echo "verify-artifacts($MODE) 通过: layout=$LAYOUT" >&2
