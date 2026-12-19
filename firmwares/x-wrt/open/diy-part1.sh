#!/usr/bin/env bash
# X-Wrt diy-part1：mt76 开源驱动 + natflow 硬件加速，112m-nmbm
# 保留 X-Wrt 风格：natflow 应用识别/向导/dashboard 不动，只加清单各一份
# 注意保留 .git（丢 .git 致版本号 unknown 打包失败）
set -euo pipefail

# Nikki main（Go 够新的树：25.12/FanchmWrt/X-Wrt）
. "$(dirname "$0")/../../../common/lib.sh"
fetch_nikki

# X-Wrt 特色主题 luci-theme-x-wrt 为源码自带，不克隆 Argon

# dnsmasq-full（adblock-fast 需要）
is_on "$WITH_ADBLOCK" && { sed -i 's/dnsmasq-full/dnsmasq/g; s/dnsmasq/dnsmasq-full/g' include/target.mk || true; }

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
