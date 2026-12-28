#!/usr/bin/env bash
# WR30U FanchmWrt 定制 diy-part1：在 feeds install 之后、defconfig 之前运行
# cwd = FanchmWrt 官方源码树根目录（官方最新版本分支，fwx/主题原生）
# 布局 stock、驱动 mt76 开源：与官方发布固件一致。本目录为开源版，
# 与闭源移植版（firmwares/fanchmwrt/closed）并存保留。
# 文件缺失时断言立即失败，不静默忽略。
set -euo pipefail

. "$(dirname "$0")/../../../common/lib.sh"

# stock 设备定义必须存在（布局与救援页 default 一致）
grep -q 'define Device/xiaomi_mi-router-wr30u-stock' \
  target/linux/mediatek/image/filogic.mk || \
  { echo "ERROR: filogic.mk 里没有 wr30u-stock 设备" >&2; exit 1; }
echo "stock 设备定义存在"

# --- Nikki（代理，单一实现）---
fetch_nikki

if is_on "$WITH_FEATURE"; then
  # --- fwx 行为管理（官方树原生：feed 包 + package/fcm 核心）---
  # luci-app-fwx-* 在官方 feeds.conf.default 的 fanchmwrt feed 里，
  # feeds install 后是 package/feeds/fanchmwrt/* 符号链接，按目录名发现追加。
  FOUND=0
  while IFS= read -r mk; do
  pkg_dir="$(dirname "$mk")"
  pkg_name="$(basename "$pkg_dir")"
  case "$pkg_name" in
    # QoS/URL 过滤为上游新增可选功能，本固件不选（其依赖 qosd/urlfilterd/tc-full 不入固件）
    luci-app-fwx-qos|luci-app-fwx-urlfilter)
      echo "跳过可选 FanchmWrt 包: $pkg_name"
      ;;
    *fwx*|*fanchm*)
      echo "发现 FanchmWrt 包: $pkg_name ($pkg_dir)"
      echo "CONFIG_PACKAGE_${pkg_name}=y" >> .config
      FOUND=$((FOUND+1))
      ;;
  esac
  done < <(find -L package/feeds/fanchmwrt -maxdepth 2 -name Makefile 2>/dev/null)

  if [ "$FOUND" -lt 19 ]; then
  echo "ERROR: fanchmwrt feed 里 fwx/fanchm 包只发现 $FOUND 个（应 >=19），feed 清单如下：" >&2
  ls package/feeds/fanchmwrt >&2 || true
  exit 1
  fi
  echo "FanchmWrt 包共发现 $FOUND 个，已追加进 .config"

  # fwx 核心与主题在官方树 package/fcm/，内核 hook 补丁在 hack-6.12 原生
  assert_files package/fcm/fwx/Makefile package/fcm/fwxd/Makefile \
  package/fcm/libfwx_common/Makefile package/fcm/shortcut-fe/Makefile \
  package/fcm/luci-theme-fanchmwrt/Makefile \
  target/linux/generic/hack-6.12/950-fwx-nf-conn-struct-user-hook.patch \
  target/linux/generic/hack-6.12/952-net-netfilter-shortcut-fe-hook.patch
  # fwxd 声明 +libmosquitto 但源码不用 MQTT、链接行也不链它（死依赖），
  # 却会把 mosquitto 拉进编译且其源码包哈希不匹配致整轮失败，剥掉。
  sed -i 's/ +libmosquitto//g' package/fcm/fwxd/Makefile
  if grep -q 'libmosquitto' package/fcm/fwxd/Makefile; then
  echo "ERROR: fwxd 死依赖 libmosquitto 未剥掉" >&2; exit 1
  fi
  echo "已剥 fwxd 死依赖 libmosquitto"
  echo "CONFIG_PACKAGE_fwxd=y" >> .config
  echo "CONFIG_PACKAGE_kmod-fwx=y" >> .config
  echo "CONFIG_PACKAGE_kmod-shortcut-fe=y" >> .config
  echo "fwx 核心包已补齐（fwxd/kmod-fwx/kmod-shortcut-fe）"

else
  echo "可选 feature: off（不启用 fwx）"
fi

# --- 断言：关键包 Makefile 必须存在（确保关键包被选中）---
bash "$(dirname "$0")/../../../common/ensure-packages.sh" master

fail=0
if is_on "$WITH_NIKKI"; then
NIKKI_PATHS=$(nikki_files)
for p in $NIKKI_PATHS
do
  if [ ! -f "$p" ]; then echo "ERROR: 缺 $p" >&2; fail=1; fi
done
fi
[ "$fail" -eq 0 ] || exit 1

# 清包扫描缓存，强制 defconfig 重新扫描 package/
rm -rf tmp/.packageinfo tmp/info 2>/dev/null || true
echo "diy-part1 断言全部通过"

# 上游 packages feed dnsdist 的 Default 模板带 PROVIDES:=dnsdist，
# 对 dnsdist 本体构成自依赖，kconfig 报 recursive dependency 致 defconfig 失败；
# 本固件不用 dnsdist，剥掉该行（上游修复后自动跳过）。
for mk in feeds/packages/net/dnsdist/Makefile package/feeds/packages/dnsdist/Makefile; do
  if [ -f "$mk" ] && grep -q '^  PROVIDES:=dnsdist$' "$mk"; then
    sed -i '/^  PROVIDES:=dnsdist$/d' "$mk"
    echo "已剥 dnsdist 自依赖 PROVIDES: $mk"
  fi
done
# 剥 PROVIDES 后清包扫描缓存，否则 defconfig 用旧 .config-package.in 仍报递归
rm -rf tmp/.packageinfo tmp/info tmp/.config-package.in 2>/dev/null || true
