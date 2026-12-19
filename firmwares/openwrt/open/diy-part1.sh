#!/usr/bin/env bash
# OpenWrt 原版 diy-part1：feeds install 后、defconfig 前，cwd=源码根
# mt76 开源驱动 + flow offload，stock 布局
set -euo pipefail

# Nikki main（Go 够新的树：25.12/FanchmWrt/X-Wrt）
. "$(dirname "$0")/../../../common/lib.sh"
fetch_nikki

# OpenWrt 官方 Bootstrap 主题为源码自带，不克隆 Argon

# 清单包补齐：feeds 符号链接正确检测，缺的从官方 packages/luci 补
bash "$(dirname "$0")/../../../common/ensure-packages.sh" master

fail=0
NIKKI_PATHS=$(nikki_files)
for p in $NIKKI_PATHS; do
  [ -f "$p" ] || { echo "ERROR: 缺 $p" >&2; fail=1; }
done
[ "$fail" -eq 0 ] || exit 1
rm -rf tmp/.packageinfo tmp/info 2>/dev/null || true
echo "diy-part1 断言通过"
