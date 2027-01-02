#!/usr/bin/env bash
# WR30U FanchmWrt 定制 diy-part1：在 feeds install 之后、defconfig 之前运行
# cwd = FanchmWrt 官方源码树根目录（官方最新版本分支，fwx/主题原生）
# 官方树是开源 mt76 驱动；闭源 mt_wifi/HNAT/WARP 从 chasey-dev 25.12
# 移植，目标设备用 stock 布局：
#   target/linux/mediatek 整体替换 + package/mtk + generic 内核层整套同步
#   （backport/pending/hack 补丁集 + config-6.12 + kernel-6.12 版本）
#   + package/kernel/linux/modules 整目录同步 + 散落件（iwinfo 补丁/包）
# 内核层必须整套同源：官方 .112 / chasey .118，只升版本号不换 generic
# 补丁集，官方 backport（如 623-pppoe）对 .118 源码无法应用（run #29 已验证）。
# modules 必须整目录同源：mediatek/generic 补丁引入的新内核符号
# （AIROHA_AN8801_PHY/AIR_AN8811HB_PHY/DWMAC_MOTORCOMM 等）靠 modules 里
# 对应 kmod 包的 KCONFIG 给出 not-set 覆盖，缺定义则内核配置阶段冒
# (NEW) 交互询问，CI 无输入直接失败（run #30 已验证）。只补单个包定义
# （旧版只补 mediatek_hnat）不够，整目录换才与补丁集对齐。
# generic 同步后把官方独有的 fwx 两补丁（950/952）原样放回 hack-6.12，
# 其余官方独有件（mt76 wed、qmi_wwan 等）与闭源/无 USB 的 WR30U 无关。
# 文件缺失时断言立即失败，不予静默忽略。
set -euo pipefail

. "$(dirname "$0")/../../../common/lib.sh"

# feature 关（最小版）不放回 fwx 内核 hook 补丁 950/952：fwx 包
# 不编入时 hook 只剩内核改动面，nf_conn/shortcut-fe 结构体钩子
# 与闭源 HNAT 拼接无收益（2027-01-02 最小版 v1 审计）。
if is_on "$WITH_FEATURE"; then
  bash "$(dirname "$0")/../../../common/closed-transplant.sh" fwx
else
  bash "$(dirname "$0")/../../../common/closed-transplant.sh" none
  for p in 950-fwx-nf-conn-struct-user-hook.patch \
           952-net-netfilter-shortcut-fe-hook.patch; do
    [ ! -e "target/linux/generic/hack-6.12/$p" ] || \
      { echo "ERROR: feature off 但 fwx hook 补丁仍在: $p" >&2; exit 1; }
  done
  echo "feature off: fwx hook 补丁 950/952 已确认不放回"
  # 清 fwx 文本残留：上游 rc.local 调 /usr/bin/fwx_app_init，
  # fwx 包不装时该文件不存在、每次开机报错。
  if [ -f package/base-files/files/etc/rc.local ]; then
    sed -i '/fwx_app_init/d' package/base-files/files/etc/rc.local
    grep -q 'fwx' package/base-files/files/etc/rc.local && \
      { echo "ERROR: rc.local 仍有 fwx 残留" >&2; exit 1; }
    echo "feature off: rc.local fwx_app_init 残留已清"
  fi
fi

# TLS 后端回 B（openssl）：ustream-ssl 上游默认变体是 mbedtls，
# 只在 config 写 libustream-openssl=y 会被默认变体冲突压掉、
# libustream-mbedtls 仍被选上（run #121 diy-part2 断言实测）。
# 把 DEFAULT_VARIANT 从 mbedtls 移到 openssl 变体。
USTREAM_MK=package/libs/ustream-ssl/Makefile
if [ -f "$USTREAM_MK" ]; then
  sed -i '/^[[:space:]]*DEFAULT_VARIANT:=1$/d' "$USTREAM_MK"
  sed -i 's/^\([[:space:]]*VARIANT:=openssl\)$/\1\n  DEFAULT_VARIANT:=1/' "$USTREAM_MK"
  grep -A5 '^define Package/libustream-openssl' "$USTREAM_MK" | grep -q 'DEFAULT_VARIANT:=1' || \
    { echo "ERROR: ustream-ssl 默认变体未切到 openssl" >&2; exit 1; }
  # 默认变体切换仍压不住 libustream-mbedtls 被选上（run #122
  # 实测），直接删 mbedtls 变体包定义：符号不存在，defconfig
  # 无从选入，openssl 为唯一 ustream 后端（与 B 基线一致）。
  sed -i '/^define Package\/libustream-mbedtls$/,/^endef$/d' "$USTREAM_MK"
  sed -i '/BuildPackage,libustream-mbedtls/d' "$USTREAM_MK"
  grep -q 'Package/libustream-mbedtls' "$USTREAM_MK" && \
    { echo "ERROR: libustream-mbedtls 包定义未删净" >&2; exit 1; }
  echo "ustream-ssl 默认变体已切 openssl，mbedtls 变体定义已删"
fi

# root 初始密码清空（与 B 基线及根 README 口径一致）：Fanch 上游
# base-files shadow 预置 root 密码哈希，最小版 v1 实测非空。
SHADOW=package/base-files/files/etc/shadow
[ -f "$SHADOW" ] || { echo "ERROR: 缺 $SHADOW" >&2; exit 1; }
sed -i 's|^root:[^:]*:[^:]*:|root::0:|' "$SHADOW"
grep -q '^root::0:' "$SHADOW" || \
  { echo "ERROR: root 密码未清空: $(grep '^root:' "$SHADOW")" >&2; exit 1; }
echo "root 初始密码已清空"

# uhttpd 参数回 B 基线（ImmortalWrt 25.12 closed 实测值）：
# Fanch 默认 max_requests=100/max_connections=300/超时 300s 在
# 256MB 下过高，且默认开 HTTPS 监听；B 为 3/100/60s/30s 且
# HTTPS 注释关闭。证书参数同步回 B（bits 256/ec P-256）。
UHTTPD_CFG=""
for f in package/network/services/uhttpd/files/uhttpd.config \
         feeds/packages/net/uhttpd/files/uhttpd.config; do
  [ -f "$f" ] && UHTTPD_CFG="$f" && break
done
[ -n "$UHTTPD_CFG" ] || { echo "ERROR: 未找到 uhttpd.config" >&2; exit 1; }
sed -i \
  -e 's|^\([[:space:]]*\)list listen_https|\1# list listen_https|' \
  -e 's|option max_requests 100|option max_requests 3|' \
  -e 's|option max_connections 300|option max_connections 100|' \
  -e 's|option script_timeout[[:space:]]*300|option script_timeout\t60|' \
  -e 's|option network_timeout[[:space:]]*300|option network_timeout\t30|' \
  -e 's|option bits[[:space:]]*2048|option bits\t\t256|' \
  -e 's|option ec_curve[[:space:]]*P-384|option ec_curve\t\tP-256|' \
  "$UHTTPD_CFG"
for kv in 'option max_requests 3' 'option max_connections 100' \
          'option script_timeout' 'option network_timeout'; do
  grep -q "$kv" "$UHTTPD_CFG" || \
    { echo "ERROR: uhttpd 参数未回 B: 缺 $kv ($UHTTPD_CFG)" >&2; exit 1; }
done
grep -qE '^[[:space:]]*list listen_https' "$UHTTPD_CFG" && \
  { echo "ERROR: uhttpd HTTPS 监听未注释关闭" >&2; exit 1; }
echo "uhttpd 参数已回 B 基线: $UHTTPD_CFG"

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
  # R1: apply-options 只写了核心三件 =n，feed 里 luci-app-fwx-* 不在
  # config 里、循环枚举不到，上游 DEFAULT_PACKAGES/包内 DEFAULT:=y
  # 会在 defconfig 把 fwx/shortcut-fe 重新选上。feature 关时必须：
  # ①枚举 feed 全部 fwx/fanchm 包逐个写 not-set（含 DEFAULT 符号）；
  # ②从 target DEFAULT_PACKAGES 剥掉 fwx 相关 token；
  # ③剥 package/fcm 与 feed fwx 包 Makefile 的 DEFAULT:=y（主题除外）。
  . "$(dirname "$0")/../../../common/lib.sh"
  for pkg in fwxd kmod-fwx kmod-shortcut-fe libfwx_common; do
    set_sym "CONFIG_PACKAGE_$pkg" n
    set_sym "CONFIG_DEFAULT_$pkg" n
  done
  while IFS= read -r mk; do
    pkg_name="$(basename "$(dirname "$mk")")"
    case "$pkg_name" in
      *fwx*|*fanchm*)
        [ "$pkg_name" = "luci-theme-fanchmwrt" ] && continue
        set_sym "CONFIG_PACKAGE_$pkg_name" n
        set_sym "CONFIG_DEFAULT_$pkg_name" n
        echo "feature off 已关: $pkg_name"
        ;;
    esac
  done < <(find -L package/feeds/fanchmwrt -maxdepth 2 -name Makefile 2>/dev/null)
  for f in target/linux/mediatek/Makefile target/linux/mediatek/image/*.mk; do
    [ -f "$f" ] || continue
    if grep -qE 'fwx|shortcut-fe' "$f"; then
      sed -i -E 's/[[:space:]]+(luci-app-fwx-[A-Za-z0-9_-]+|luci-i18n-fwx-[A-Za-z0-9_-]+|fwxd|kmod-fwx|kmod-shortcut-fe|libfwx_common)([[:space:]]|$)/ /g' "$f"
      echo "已从 $f 的 DEFAULT_PACKAGES 剥 fwx token"
    fi
  done
  # Fanch 上游把整套 fwx 写进 include/target.mk 的
  # DEFAULT_PACKAGES.router（一行一包）：不剥这里，CONFIG_DEFAULT_*
  # 恒为 y，fwx app 因依赖 fwxd=n 符号不可见、defconfig 按默认
  # 写回 =m，.config 里写多少遍 =n 都压不住（run 53292224908、
  # 53292977283 两轮实测）。整行删除 token 并断言无残留。
  if [ -f include/target.mk ]; then
    sed -i -E '/^[[:space:]]*(luci-app-fwx-[A-Za-z0-9_-]+|luci-i18n-fwx-[A-Za-z0-9_-]+|fwxd|kmod-fwx|kmod-shortcut-fe|libfwx_common)[[:space:]]*\\?$/d' \
      include/target.mk
    if grep -qE 'fwx|shortcut-fe' include/target.mk; then
      echo "ERROR: include/target.mk 仍有 fwx token:" >&2
      grep -nE 'fwx|shortcut-fe' include/target.mk >&2
      exit 1
    fi
    echo "已从 include/target.mk DEFAULT_PACKAGES.router 剥 fwx token"
  fi
  # sysupgrade 保留清单里的 /etc/fwxd/ 同为 fwx 文本残留，一并清。
  if [ -f package/base-files/files/etc/sysupgrade.conf ]; then
    sed -i '/fwx/d' package/base-files/files/etc/sysupgrade.conf
    echo "feature off: sysupgrade.conf fwx 残留已清"
  fi
  for mk in package/fcm/fwx/Makefile package/fcm/fwxd/Makefile \
            package/fcm/libfwx_common/Makefile package/fcm/shortcut-fe/Makefile; do
    [ -f "$mk" ] && sed -i '/^[[:space:]]*DEFAULT[[:space:]]*:=/d' "$mk"
  done
  while IFS= read -r mk; do
    case "$mk" in *luci-theme-fanchmwrt*) continue;; esac
    sed -i '/^[[:space:]]*DEFAULT[[:space:]]*:=/d' "$mk"
  done < <(find -L package/feeds/fanchmwrt -maxdepth 2 -name Makefile 2>/dev/null | grep -E 'fwx|fanchm' || true)
  rm -rf tmp/.packageinfo tmp/info 2>/dev/null || true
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
