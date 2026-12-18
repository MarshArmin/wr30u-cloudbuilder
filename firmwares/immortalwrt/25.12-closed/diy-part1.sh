#!/usr/bin/env bash
set -euo pipefail
# Nikki 钉 v1.27.0；Argon 用 feed 版（克隆会重复定义）
. "$(dirname "$0")/../../../common/lib.sh"
bash "$(dirname "$0")/../../../common/apply-hnat-vlan-mac-guard.sh"
fetch_nikki
bash "$(dirname "$0")/../../../common/ensure-packages.sh" master
fail=0
NIKKI_PATHS=$(nikki_files)
for p in $NIKKI_PATHS package/feeds/luci/luci-theme-argon/Makefile; do
  [ -f "$p" ] || { echo "ERROR: 缺 $p" >&2; fail=1; }
done
[ "$fail" -eq 0 ] || exit 1
rm -rf tmp/.packageinfo tmp/info 2>/dev/null || true
echo "diy-part1 断言通过"
