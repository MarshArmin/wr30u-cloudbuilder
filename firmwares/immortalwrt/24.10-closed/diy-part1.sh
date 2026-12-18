#!/usr/bin/env bash
# ImmortalWrt 24.10 diy-part1：padavanonly 2410 闭源树，stock 布局
# Nikki 钉 v1.27.0；Argon/yq/清单包用 feed 版（克隆会重复定义）
set -euo pipefail
. "$(dirname "$0")/../../../common/lib.sh"
# stock 设备上游 IMAGE_SIZE=34816k 小于 stock ubi 分区（0x4e00000=78MB），
# 带 Nikki 的 sysupgrade 超过该值会被 check-size 拒绝；按分区实际大小修正。
sed -i '/define Device\/xiaomi_mi-router-wr30u-stock/,/^endef/ s/IMAGE_SIZE := 34816k/IMAGE_SIZE := 77824k/' \
  target/linux/mediatek/image/mt7981.mk
grep -A8 'define Device/xiaomi_mi-router-wr30u-stock' target/linux/mediatek/image/mt7981.mk | grep -q 'IMAGE_SIZE := 77824k' || \
  { echo "ERROR: stock IMAGE_SIZE 修正未生效" >&2; exit 1; }
fetch_nikki
bash "$(dirname "$0")/../../../common/ensure-packages.sh" openwrt-24.10
fail=0
NIKKI_PATHS=$(nikki_files)
for p in $NIKKI_PATHS \
         package/feeds/packages/yq/Makefile package/feeds/luci/luci-theme-argon/Makefile; do
  [ -f "$p" ] || { echo "ERROR: 缺 $p" >&2; fail=1; }
done
[ "$fail" -eq 0 ] || exit 1
rm -rf tmp/.packageinfo tmp/info 2>/dev/null || true
echo "diy-part1 断言通过"
