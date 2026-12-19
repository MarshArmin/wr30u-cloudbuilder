#!/usr/bin/env bash
# HNAT VLAN+MAC 守卫补丁（chasey-dev#137）：出口为改过 MAC 的 VLAN 设备时
# 不绑 HNAT、走 CPU 转发，防 WiFi 流绑 PPE 后断流。幂等：上游已修则跳过；
# 无法应用立即终止构建并报错，不予静默忽略。cwd = 源码树根目录。
set -euo pipefail
TARGET=target/linux/mediatek/files-6.12/drivers/net/ethernet/mediatek/mtk_hnat/hnat_nf_hook.c
PATCH="$(cd "$(dirname "$0")" && pwd)/patches/hnat-vlan-mac-guard.patch"
[ -f "$TARGET" ] || { echo "ERROR: 缺 HNAT 目标文件 $TARGET" >&2; exit 1; }
if grep -q 'is_vlan_dev(out)' "$TARGET"; then
  echo "HNAT VLAN+MAC 守卫已存在（上游已修或已打），跳过"
  exit 0
fi
patch -p1 --dry-run < "$PATCH" >/dev/null || { echo "ERROR: HNAT 补丁无法应用，上游可能已改动，请人工核对" >&2; exit 1; }
patch -p1 < "$PATCH"
grep -q 'is_vlan_dev(out)' "$TARGET" && grep -q 'linux/if_vlan.h' "$TARGET" || { echo "ERROR: HNAT 补丁断言失败" >&2; exit 1; }
echo "HNAT VLAN+MAC 守卫补丁已应用"
