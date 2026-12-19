#!/usr/bin/env bash
# B阶段专用静态检查（ImmortalWrt 25.12 Closed 最小闭源，HNAT/WARP/WED/TurboACC 全关）
# 用法: b-stage-check.sh pre   （源码根，defconfig+diy-part2 后）
#       b-stage-check.sh post  （源码根，编译后，查 rootfs+manifest）
# 每项输出实际检测值；任一 FAIL 退出非零，禁止发布。
set -uo pipefail
MODE="${1:?usage: b-stage-check.sh pre|post}"
fail=0
ok()   { echo "B-CHECK OK   $1"; }
bad()  { echo "B-CHECK FAIL $1" >&2; fail=$((fail+1)); }
cfg()  { grep -E "^$1=" .config 2>/dev/null | head -1; }

echo "=== B阶段检查 mode=$MODE ==="
# 设备与布局
dev=$(grep -E '^CONFIG_TARGET_DEVICE_.*wr30u.*=y' .config || true)
[ "$dev" = "CONFIG_TARGET_DEVICE_mediatek_filogic_DEVICE_xiaomi_mi-router-wr30u-stock=y" ] \
  && ok "device=$dev" || bad "device 异常: $dev"
# 闭源必需件必须 =y 进 rootfs；=m 只编独立包、不进固件，B 模式不放行
for s in CONFIG_PACKAGE_kmod-mt_wifi CONFIG_PACKAGE_kmod-conninfra \
         CONFIG_PACKAGE_switch CONFIG_PACKAGE_mii_mgr CONFIG_PACKAGE_regs \
         CONFIG_PACKAGE_datconf CONFIG_PACKAGE_wifi-dats \
         CONFIG_PACKAGE_mtwifi-cfg-ucode CONFIG_PACKAGE_ucode-mod-datconf; do
  [ "$(cfg $s)" = "$s=y" ] && ok "$s=y" || bad "$s 实际=$(cfg $s)（必须 =y，=m 不进 rootfs）"
done
# HNAT/WARP 是 mt_wifi 包级硬依赖（Makefile +kmod-mediatek_hnat +kmod-warp），
# kmod-nft-offload 是 firewall4 包级硬依赖（+kmod-nft-offload，#88 实测写 =n
# 后 defconfig 回选 =y），三者包层面都关不掉、强关等于关驱动/防火墙；
# B阶段靠 uci-defaults 运行时禁用（下方验 fastpath/flow_offloading 内容）。
for s in CONFIG_PACKAGE_kmod-mediatek_hnat CONFIG_PACKAGE_kmod-warp \
         CONFIG_PACKAGE_kmod-nft-offload; do
  echo "B-CHECK 依赖件 $s 实际=$(cfg $s)（允许 =y，运行时禁用）"
done
# 其余加速件必须关
for s in CONFIG_PACKAGE_luci-app-turboacc-mtk CONFIG_PACKAGE_kmod-natflow \
         CONFIG_PACKAGE_kmod-shortcut-fe CONFIG_PACKAGE_kmod-fwx; do
  [ "$(cfg $s)" = "$s=y" ] && bad "$s 仍 =y（B阶段必须关）" || ok "$s 未选中 ($(cfg $s))"
done
grep -qiE '^CONFIG_PACKAGE_kmod-.*wed.*=y' .config && bad "WED 相关包仍选中: $(grep -iE '^CONFIG_PACKAGE_kmod-.*wed.*=y' .config)" || ok "WED 未选中"
# feeds 类型：src-git 与 src-git-full 均为 scripts/feeds 合法类型（后者全历史克隆），
# 不得把 src-git-full 判 FAIL。workflow 顺序是先 feeds update/install、后 diy-part1，
# diy-part1 里再把 src-git 转 src-git-full 已晚于克隆、对本轮已装 feeds 无效，
# 故此处只记录实际形态，未知 src-* 类型才 FAIL。
for ff in feeds.conf feeds.conf.default; do
  [ -f "$ff" ] || continue
  while read -r ftype fname _; do
    case "$ftype" in
      src-git|src-git-full|src-link|src-cpy|src-svn|src-hg|src-bzr|src-darcs) ok "feeds $ff: $fname=$ftype（合法）" ;;
      src-*) bad "feeds $ff: $fname 未知类型 $ftype" ;;
    esac
  done < <(grep -E '^src-' "$ff" || true)
done
# DTS/recipe/board.d/默认IP：pre 时机在内核补丁应用前且 recipe/board 串形与
# compatible 串不同，pre 查必误报；统一推迟到 post（编译后源码+rootfs 实查）。
if [ "$MODE" = post ]; then
  dts=$(find target/linux/mediatek/dts -iname '*wr30u*' 2>/dev/null | head -5); echo "B-CHECK DTS文件: $dts"
  [ -n "$dts" ] && ok "WR30U DTS 存在" || bad "WR30U DTS 缺失"
  grep -rq 'define Device/xiaomi_mi-router-wr30u-stock' target/linux/mediatek/image/ 2>/dev/null \
    && ok "image recipe 含 Device/xiaomi_mi-router-wr30u-stock" || bad "image recipe 缺 wr30u-stock 定义"
  bnet=$(grep -rl 'xiaomi,mi-router-wr30u-stock' target/linux/mediatek/filogic/base-files/etc/board.d/ package/base-files/files/etc/board.d/ 2>/dev/null | head -3)
  echo "B-CHECK board.d文件: $bnet"
  # 口序定义可能在 case 后数行内，取 wr30u 段后 10 行查 lan2/lan3/lan4/wan
  if [ -n "$bnet" ] && grep -rh -A10 'xiaomi,mi-router-wr30u-stock' $bnet 2>/dev/null | grep -q 'lan2.*lan3.*lan4'; then
    ok "board.d 口序 lan2 lan3 lan4 + wan（原生）"
  else bad "board.d 口序异常（文件: $bnet）"; fi
  grep -rq "192.168.30.1" files/ package/base-files/files/bin/config_generate 2>/dev/null \
    && ok "默认管理IP预置 192.168.30.1" || bad "默认管理IP预置缺失"
fi
# 诊断脚本与防加速 uci-defaults 已注入
[ -x files/usr/sbin/wr30u-diag ] && ok "诊断脚本 files/usr/sbin/wr30u-diag 已注入" || bad "诊断脚本未注入"
[ -x files/etc/uci-defaults/96-b-stage-no-accel ] && ok "防加速 uci-defaults 已注入" || bad "防加速 uci-defaults 未注入"
grep -q "fastpath='disabled'" files/etc/uci-defaults/96-b-stage-no-accel 2>/dev/null \
  && ok "运行时禁用 fastpath=disabled 已写入" || bad "运行时禁用 fastpath 未写入"
grep -q "flow_offloading='0'" files/etc/uci-defaults/96-b-stage-no-accel 2>/dev/null \
  && grep -q "flow_offloading_hw='0'" files/etc/uci-defaults/96-b-stage-no-accel 2>/dev/null \
  && ok "运行时禁用 flow_offloading=0/flow_offloading_hw=0 已写入" \
  || bad "运行时禁用 flow_offloading 未写入"

if [ "$MODE" = post ]; then
  ROOT=$(find build_dir -maxdepth 3 -type d -name 'root-mediatek' 2>/dev/null | head -1); [ -n "$ROOT" ] || ROOT=$(find build_dir -maxdepth 3 -type d -name 'root-*' 2>/dev/null | head -1)
  echo "B-CHECK rootfs=$ROOT"
  [ -n "$ROOT" ] || bad "rootfs 未找到"
  if [ -n "$ROOT" ]; then
    for m in mt_wifi conninfra; do
      f=$(find "$ROOT/lib/modules" -iname "*$m*" 2>/dev/null | head -3)
      [ -n "$f" ] && ok "模块 $m: $f" || bad "模块 $m 缺失"
    done
    for m in hnat warp; do
      f=$(find "$ROOT/lib/modules" -iname "*$m*" 2>/dev/null | head -3)
      echo "B-CHECK 依赖模块 $m: ${f:-不在rootfs}（允许存在，运行时禁用）"
    done
    for m in wed natflow shortcut; do
      f=$(find "$ROOT/lib/modules" -iname "*$m*" 2>/dev/null | head -3)
      [ -z "$f" ] && ok "加速模块 $m 不在 rootfs" || bad "加速模块 $m 残留: $f"
    done
    for b in switch mii_mgr regs datconf; do
      f=$(find "$ROOT/usr/sbin" "$ROOT/sbin" "$ROOT/usr/bin" -name "$b" 2>/dev/null | head -1)
      echo "B-CHECK 用户态 $b: ${f:-未找到(可能为库/脚本形态)}"
    done
    # vermagic 一致性
    vm=$(find "$ROOT/lib/modules" -maxdepth 1 -type d | tail -1); echo "B-CHECK modules目录: $vm"
    [ -f "$ROOT/etc/config/network" ] && { ok "/etc/config/network 存在"; cat "$ROOT/etc/config/network"; } || echo "B-CHECK /etc/config/network 由首次启动生成（board.d+config_generate）"
    [ -f "$ROOT/etc/config/dhcp" ] && { ok "/etc/config/dhcp 存在"; grep -E "start|limit|leasetime" "$ROOT/etc/config/dhcp"; } || echo "B-CHECK /etc/config/dhcp 由首次启动生成"
    ls "$ROOT/etc/board.d/" 2>/dev/null
    # 排除 B 阶段自己的禁用脚本；只查会启用加速的引用（fastpath=mediatek_hnat 等）
    en=$(grep -rlE "fastpath=.?mediatek_hnat|turboacc.*enable" "$ROOT/etc/uci-defaults/" "$ROOT/etc/init.d/" 2>/dev/null | grep -v '96-b-stage-no-accel' || true)
    [ -z "$en" ] && ok "rootfs 无启用 HNAT 的首次启动引用" || bad "rootfs 首次启动脚本启用 HNAT: $en"
    grep -q "fastpath='disabled'" "$ROOT/etc/uci-defaults/96-b-stage-no-accel" 2>/dev/null \
      && ok "rootfs 含 fastpath=disabled 禁用脚本" || bad "rootfs 缺 fastpath=disabled 禁用脚本"
    grep -q "flow_offloading='0'" "$ROOT/etc/uci-defaults/96-b-stage-no-accel" 2>/dev/null \
      && grep -q "flow_offloading_hw='0'" "$ROOT/etc/uci-defaults/96-b-stage-no-accel" 2>/dev/null \
      && ok "rootfs 含 flow_offloading=0 禁用脚本" || bad "rootfs 缺 flow_offloading=0 禁用脚本"
    en2=$(grep -rlE "flow_offloading(_hw)?=.?1" "$ROOT/etc/uci-defaults/" 2>/dev/null | grep -v '96-b-stage-no-accel' || true)
    [ -z "$en2" ] && ok "rootfs 无启用 flow_offloading 的首次启动引用" || bad "rootfs 首次启动脚本启用 flow_offloading: $en2"
    [ -x "$ROOT/usr/sbin/wr30u-diag" ] && ok "rootfs 含 wr30u-diag" || bad "rootfs 缺 wr30u-diag"
  fi
  MAN=$(find bin/targets -iname '*.manifest' ! -iname Packages.manifest ! -path '*/packages/*' | head -1)
  echo "B-CHECK manifest=$MAN"
  [ -n "$MAN" ] || bad "manifest 未找到"
  for p in kmod-mt_wifi kmod-conninfra switch datconf wifi-dats; do
    [ -n "$MAN" ] && grep -q "^$p - " "$MAN" && ok "manifest 含 $p" || bad "manifest 缺 $p"
  done
  for p in kmod-mediatek_hnat kmod-warp kmod-nft-offload; do
    grep -q "^$p - " "$MAN" && echo "B-CHECK manifest 依赖件 $p 存在（允许，运行时禁用）" || echo "B-CHECK manifest 无 $p"
  done
  for p in luci-app-turboacc-mtk kmod-natflow; do
    grep -q "^$p - " "$MAN" && bad "manifest 残留 $p" || ok "manifest 无 $p"
  done
fi
[ "$fail" -eq 0 ] && echo "=== B阶段检查全部通过 ===" || echo "=== B阶段检查失败 $fail 项，禁止发布 ===" >&2
exit $fail
