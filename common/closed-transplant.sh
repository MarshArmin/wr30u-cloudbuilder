#!/usr/bin/env bash
# 闭源 mt_wifi/HNAT/WARP 移植（单一实现）：从 chasey-dev 25.12 整棵搬
# mediatek target + package/mtk + generic 内核层 + modules + iwinfo，
# 目标设备 stock 布局。用法: closed-transplant.sh [fwx|none|xwrt]
#   fwx  = FanchmWrt（放回 fwx 两 hook 补丁）
#   xwrt = X-Wrt（放回其独有 hack 补丁，如 natflow）
#   none = 其余官方树（不放回独有补丁）
# 背景与各步来历见 firmwares/fanchmwrt/closed/diy-part1.sh 头部注释（run #29-#32）。
set -euo pipefail
MODE="${1:-none}"
. "$(dirname "$0")/lib.sh"

CLOSED_REPO="https://github.com/chasey-dev/immortalwrt-mt798x-rebase.git"
CLOSED_BRANCH="25.12"
WR30U_DTS="target/linux/mediatek/dts/mt7981b-xiaomi-mi-router-wr30u-stock.dts"

# --- 闭源栈移植（幂等：已移植过则跳过）---
if [ -f "$WR30U_DTS" ] && [ -f package/mtk/drivers/mt_wifi/Makefile ]; then
  echo "闭源栈已移植，跳过"
else
  TMP=$(mktemp -d)
  trap 'rm -rf "$TMP"' EXIT
  # 移植差异审计（P1）：整目录替换前记录目标树原有 KernelPackage 定义，
  # 替换后对比丢失项。已知丢失 nf-xtables 已在下方恢复；其余丢失
  # 先警告并记录，关键包丢失直接失败（防 x_tables.ko 类问题晚暴露）。
  grep -rhoE '^define KernelPackage/[A-Za-z0-9_-]+' \
    package/kernel/linux/modules/ 2>/dev/null | sort -u > "$TMP/kpkg-before.txt" || true

  git clone --depth 1 -b "$CLOSED_BRANCH" --filter=blob:none --sparse \
    "$CLOSED_REPO" "$TMP/closed"
  # 记录闭源栈确切提交，供 Release 说明列明版本
  printf '%s@%s\n' "$CLOSED_BRANCH" \
    "$(git -C "$TMP/closed" rev-parse --short=7 HEAD)" > .wr30u-closed-base
  git -C "$TMP/closed" sparse-checkout set \
    target/linux/mediatek package/mtk \
    package/network/utils/iwinfo package/network/utils/iwinfo-ucode \
    package/network/config/netifd package/network/config/wifi-scripts \
    package/network/services/dnsmasq package/kernel/linux/files \
    target/linux/generic \
    package/kernel/linux/modules
  # mediatek target 整体替换：闭源驱动的 DTS/分区/内核补丁/默认包都在里面
  rm -rf target/linux/mediatek
  cp -r "$TMP/closed/target/linux/mediatek" target/linux/mediatek
  # autocore 是 ImmortalWrt emortal 包，官方树没有，从默认包里去掉
  sed -i 's/ autocore$//' target/linux/mediatek/Makefile
  rm -rf package/mtk
  cp -r "$TMP/closed/package/mtk" package/mtk
  # generic 内核层整套同步闭源底座：补丁集与内核版本同源才打得上。
  # 先留官方独有的 fwx 两补丁，同步完原样放回（fwx 核心靠它们 hook）。
  mkdir -p "$TMP/fwx-hack"
  if [ "$MODE" = fwx ]; then
    for patch in 950-fwx-nf-conn-struct-user-hook.patch \
                 952-net-netfilter-shortcut-fe-hook.patch; do
      cp "target/linux/generic/hack-6.12/$patch" "$TMP/fwx-hack/$patch"
    done
  elif [ "$MODE" = xwrt ]; then
    # X-Wrt 独有 hack 补丁（natflow 等）先留存，同步后只放回闭源底座没有的
    cp target/linux/generic/hack-6.12/*.patch "$TMP/fwx-hack/" 2>/dev/null || true
  fi
  for sub in backport-6.12 pending-6.12 hack-6.12; do
    rm -rf "target/linux/generic/$sub"
    cp -r "$TMP/closed/target/linux/generic/$sub" "target/linux/generic/$sub"
  done
  cp "$TMP/closed/target/linux/generic/config-6.12" target/linux/generic/config-6.12
  cp "$TMP/closed/target/linux/generic/kernel-6.12" target/linux/generic/kernel-6.12
  for patch in "$TMP"/fwx-hack/*.patch; do
    [ -e "$patch" ] || continue
    base=$(basename "$patch")
    [ -e "target/linux/generic/hack-6.12/$base" ] || cp "$patch" "target/linux/generic/hack-6.12/$base"
  done
  echo "generic 内核层已整套同步闭源底座（mode=$MODE 独有补丁已放回）"
  # hack 补丁 735-net-phy-realtek-rtl8261n 引用的驱动源码在
  # generic/files/ 下，不在补丁目录里；x-wrt 等官方树没有这份，
  # 只搬补丁会在 toolchain 步报 can't open rtl8261n/Kconfig（run #49）。
  mkdir -p target/linux/generic/files/drivers/net/phy
  rm -rf target/linux/generic/files/drivers/net/phy/rtl8261n
  cp -r "$TMP/closed/target/linux/generic/files/drivers/net/phy/rtl8261n" \
        target/linux/generic/files/drivers/net/phy/rtl8261n
  echo "rtl8261n 驱动源码已随 hack 补丁一并移植"
  # iwinfo-ucode 是 mtwifi-cfg-ucode 的依赖，官方树没有，整体迁移
  # （run #29 日志 WARNING: dependency on 'iwinfo-ucode' does not exist）
  rm -rf package/network/utils/iwinfo-ucode
  cp -r "$TMP/closed/package/network/utils/iwinfo-ucode" \
        package/network/utils/iwinfo-ucode
  # iwinfo 整目录换闭源底座：mt798x 后端补丁（LuCI 无线状态靠它）
  # 0003 补丁让 libiwinfo 链接 -ll1parser，Makefile 里对应
  # DEPENDS +libl1parser 只在 chasey 版有；只搬补丁不搬 Makefile，
  # iwinfo 会在 l1parser 编好前抢先链接，cannot find -ll1parser
  # 导致整轮构建失败（run #31 已验证）。两树 iwinfo 同版本，整目录换安全。
  rm -rf package/network/utils/iwinfo
  cp -r "$TMP/closed/package/network/utils/iwinfo" \
        package/network/utils/iwinfo
  echo "iwinfo 已整目录同步闭源底座（含 +libl1parser 依赖）"
  # modules 整目录同步闭源底座：kmod 包定义与内核补丁集同源，
  # 新符号的 KCONFIG 覆盖齐全，内核配置不冒 (NEW) 询问（run #30）。
  # 选中 kmod 的定义两树一致，差异只是 chasey 多的包定义与未选包的
  # KCONFIG 微调，整目录换不影响已选包。
  rm -rf package/kernel/linux/modules
  cp -r "$TMP/closed/package/kernel/linux/modules" \
        package/kernel/linux/modules
  echo "package/kernel/linux/modules 已整目录同步闭源底座"
  grep -rhoE '^define KernelPackage/[A-Za-z0-9_-]+' \
    package/kernel/linux/modules/ 2>/dev/null | sort -u > "$TMP/kpkg-after.txt" || true
  LOST=$(comm -23 "$TMP/kpkg-before.txt" "$TMP/kpkg-after.txt" || true)
  if [ -n "$LOST" ]; then
    echo "WARN: 移植后丢失的 KernelPackage 定义（需审计是否被已选包依赖）:"
    echo "$LOST"
    echo "$LOST" > .wr30u-transplant-lost-kpkg.txt
  else
    echo "移植差异审计：无 KernelPackage 定义丢失"
  fi

  # 用户态补齐（2027-01-02 审计）：此前只搬内核侧，netifd/wifi-scripts/
  # dnsmasq 留目标树版本与 chasey 内核/mediatek 层拼接。逐文件 diff
  # chasey 与 fanch/openwrt 两树后确认差异虽小但真实存在（netifd
  # utils.uc 的 dump 解析、wifi-scripts vendor_vht、dnsmasq resolv
  # 迁移、conntrack sysctl），整目录/整文件同步闭源底座消除拼接面；
  # base-files/firewall4 含目标树自有功能（fwx product_feature、
  # fullcone 补丁）不整目录换，只补 boot 的 resolv.conf.auto 链接。
  cp "$TMP/closed/package/network/config/netifd/files/lib/netifd/utils.uc" \
     package/network/config/netifd/files/lib/netifd/utils.uc
  rm -rf package/network/config/wifi-scripts
  cp -r "$TMP/closed/package/network/config/wifi-scripts" \
        package/network/config/wifi-scripts
  for f in 50-dnsmasq-migrate-resolv-conf-auto.sh dhcp.conf dnsmasq.init; do
    cp "$TMP/closed/package/network/services/dnsmasq/files/$f" \
       "package/network/services/dnsmasq/files/$f"
  done
  cp "$TMP/closed/package/kernel/linux/files/sysctl-nf-conntrack.conf" \
     package/kernel/linux/files/sysctl-nf-conntrack.conf
  grep -q 'ln -sf /tmp/resolv.conf.d/resolv.conf.auto /tmp/resolv.conf.auto' \
      package/base-files/files/etc/init.d/boot || \
    sed -i 's|ln -sf /tmp/resolv.conf.d/resolv.conf.auto /tmp/resolv.conf|ln -sf /tmp/resolv.conf.d/resolv.conf.auto /tmp/resolv.conf.auto\n\tln -sf /tmp/resolv.conf.d/resolv.conf.auto /tmp/resolv.conf|' \
      package/base-files/files/etc/init.d/boot
  echo "用户态已补齐闭源底座（netifd/wifi-scripts/dnsmasq/conntrack/boot）"

  trap - EXIT; rm -rf "$TMP"
fi

# x-wrt 选包使 NF_LOG_IPV6 变为可见新符号，generic 配置无值会冒 (NEW)
# 询问挂死 syncconfig（run #50 x-wrt-closed）；无值时写 not set，
# 真有 kmod 选它时包 KCONFIG 覆盖仍生效。
grep -q '^CONFIG_NF_LOG_IPV6=\|^# CONFIG_NF_LOG_IPV6 is not set' target/linux/generic/config-6.12 || \
  echo '# CONFIG_NF_LOG_IPV6 is not set' >> target/linux/generic/config-6.12
grep -q 'CONFIG_NF_LOG_IPV6' target/linux/generic/config-6.12 || \
  { echo "ERROR: config-6.12 未写入 NF_LOG_IPV6（run #50）" >&2; exit 1; }
# MTD_SPLIT_EROFS_ROOT 同理：闭源底座使该符号变为可见新符号，generic
# 配置无值会冒 (NEW) 询问挂死 syncconfig（run #55 x-wrt-closed）；
# 无值时写 not set，真有选它时包 KCONFIG 覆盖仍生效。
grep -q '^CONFIG_MTD_SPLIT_EROFS_ROOT=\|^# CONFIG_MTD_SPLIT_EROFS_ROOT is not set' target/linux/generic/config-6.12 || \
  echo '# CONFIG_MTD_SPLIT_EROFS_ROOT is not set' >> target/linux/generic/config-6.12
grep -q 'CONFIG_MTD_SPLIT_EROFS_ROOT' target/linux/generic/config-6.12 || \
  { echo "ERROR: config-6.12 未写入 MTD_SPLIT_EROFS_ROOT（run #55）" >&2; exit 1; }
# x-wrt 选 kmod-nf-ipt（natflow 依赖链），ip_tables.ko 依赖 x_tables.ko；
# x-wrt 原生 modules/netfilter.mk 有 kmod-nf-xtables 包提供 x_tables.ko 且
# nf-ipt DEPENDS 它，但移植整目录换成闭源底座 modules 后该包定义丢失，
# 打包报 missing x_tables.ko（run #64、#71）。上一版修法把
# NETFILTER_XTABLES 固定 =y 且删 include/netfilter.mk 里不存在的
# nf_add,NF_IPT/IPT_CORE 行（真行是 nf_add,NF_XTABLES），无效且 =y 会让
# NF_XTABLES-m 为空。正确修法：恢复 nf-xtables 包定义并给 nf-ipt 加
# DEPENDS，NETFILTER_XTABLES 保持 =m（filogic config 已是 m）。
if [ "$MODE" = xwrt ]; then
  NF_MK=package/kernel/linux/modules/netfilter.mk
  grep -q '^define KernelPackage/nf-xtables$' "$NF_MK" || cat >> "$NF_MK" <<'EOF'

define KernelPackage/nf-xtables
  SUBMENU:=$(NF_MENU)
  TITLE:=Netfilter Xtables support
  KCONFIG:=$(KCONFIG_NF_XTABLES)
  FILES:=$(foreach mod,$(NF_XTABLES-m),$(LINUX_DIR)/net/$(mod).ko)
  AUTOLOAD:=$(call AutoProbe,$(notdir $(NF_XTABLES-m)))
endef

$(eval $(call KernelPackage,nf-xtables))
EOF
  grep -q 'DEPENDS:=+kmod-nf-xtables' "$NF_MK" || \
    sed -i '/^define KernelPackage\/nf-ipt$/,/^endef$/s/^  KCONFIG:=\$(KCONFIG_NF_IPT)$/&\n  DEPENDS:=+kmod-nf-xtables/' "$NF_MK"
  grep -q '^define KernelPackage/nf-xtables$' "$NF_MK" && \
  grep -q 'DEPENDS:=+kmod-nf-xtables' "$NF_MK" || \
    { echo "ERROR: nf-xtables 包定义/依赖未恢复（run #71）" >&2; exit 1; }
  echo "x-wrt kmod-nf-xtables 包定义已恢复（run #71）"
fi
# mtk 闭源内核模块不是 warning-clean，官方树内核带 -Werror（其自家
# fwx 包 Makefile 自带一串 -Wno-error= 即证据），warp wed.c 的
# missing-prototypes/unused-label 警告被升成错误导致整轮构建失败（run #32，
# 编译步 36 分钟）。给 warp/mt_wifi 的 Build/Compile 加
# KCFLAGS="-Wno-error"（与 fwx 同路，KCFLAGS 在内核 Makefile 里
# 排在 -Werror 之后生效）；mt_wifi 尚未构建至该模块、同为闭源模块一并处理。
# conninfra 已编过不动。ImmortalWrt 原生 chasey 树 warp 能编过
# （#25 六套全通），其余套无 mtk 模块，只 fanchmwrt 移植需要。
for mk in package/mtk/drivers/warp/Makefile \
          package/mtk/drivers/mt_wifi/Makefile; do
  grep -q 'KCFLAGS="-Wno-error"' "$mk" || \
    sed -i 's/^\t\tmodules$/\t\tKCFLAGS="-Wno-error" \\\n\t\tmodules/' "$mk"
  grep -q 'KCFLAGS="-Wno-error"' "$mk" || \
    { echo "ERROR: $mk 未加上 KCFLAGS=-Wno-error（run #32）" >&2; exit 1; }
done
echo "warp/mt_wifi 已加 KCFLAGS=-Wno-error"

# 移植断言：大分区 DTS/设备定义/闭源驱动/HNAT 定义缺一不可
assert_files "$WR30U_DTS" \
  target/linux/mediatek/image/filogic-ext.mk \
  package/mtk/drivers/mt_wifi/Makefile \
  package/mtk/drivers/warp/Makefile \
  package/mtk/drivers/conninfra/Makefile \
  package/mtk/applications/mtwifi-cfg-ucode/Makefile \
  package/mtk/applications/luci-app-mtwifi-cfg/Makefile \
  package/mtk/applications/luci-app-turboacc-mtk/Makefile \
  package/network/utils/iwinfo-ucode/Makefile \
  package/mtk/applications/l1parser/Makefile \
  target/linux/generic/files/drivers/net/phy/rtl8261n/Kconfig \
  target/linux/generic/hack-6.12/299-add-wext-kconfig.patch \
  target/linux/generic/backport-6.12/623-v6.18-pppoe-remove-rwlock-usage.patch
grep -q 'define Device/xiaomi_mi-router-wr30u-stock' \
  target/linux/mediatek/image/filogic.mk || \
  { echo "ERROR: filogic.mk 里没有 wr30u-stock 设备" >&2; exit 1; }
# 补丁引入新符号对应的 kmod 定义必须在（缺了内核配置冒 (NEW) 挂，run #30）
for pkg in mediatek_hnat phy-airoha-an8801sb phy-air_an8811hb dwmac-motorcomm; do
  grep -rq "^define KernelPackage/$pkg\$" package/kernel/linux/modules/ || \
    { echo "ERROR: modules 里缺 kmod-$pkg 包定义" >&2; exit 1; }
done
grep -q '+libl1parser' package/network/utils/iwinfo/Makefile || \
  { echo "ERROR: iwinfo Makefile 缺 +libl1parser 依赖（run #31）" >&2; exit 1; }
# 用户态补齐断言：同步标记缺一即移植面又漏了
grep -q 'vendor_vht' package/network/config/wifi-scripts/files/lib/netifd/hostapd.sh || \
  { echo "ERROR: wifi-scripts 未同步闭源底座（缺 vendor_vht）" >&2; exit 1; }
grep -q 'nf_conntrack_max=65536' package/kernel/linux/files/sysctl-nf-conntrack.conf || \
  { echo "ERROR: conntrack sysctl 未同步闭源底座" >&2; exit 1; }
grep -q 'ln -sf /tmp/resolv.conf.d/resolv.conf.auto /tmp/resolv.conf.auto' \
    package/base-files/files/etc/init.d/boot || \
  { echo "ERROR: boot 未补 resolv.conf.auto 链接" >&2; exit 1; }
echo "闭源栈移植断言通过"

# HNAT VLAN+MAC 断流防护（本地补丁，见 common/patches/）
bash "$(dirname "$0")/apply-hnat-vlan-mac-guard.sh"

