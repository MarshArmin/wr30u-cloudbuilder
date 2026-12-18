#!/usr/bin/env bash
# 闭源版 diy-part1：官方树 + 闭源移植（stock 布局），其余同开源版
set -euo pipefail
. "$(dirname "$0")/../../../common/lib.sh"
bash "$(dirname "$0")/../../../common/closed-transplant.sh" none
fetch_nikki
bash "$(dirname "$0")/../../../common/ensure-packages.sh" master
fail=0
NIKKI_PATHS=$(nikki_files)
for p in $NIKKI_PATHS; do [ -f "$p" ] || { echo "ERROR: 缺 $p" >&2; fail=1; }; done
[ "$fail" -eq 0 ] || exit 1
rm -rf tmp/.packageinfo tmp/info 2>/dev/null || true
echo "diy-part1 断言通过"
