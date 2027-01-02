#!/usr/bin/env bash
# 闭源 FanchmWrt 最小版 post 检查（编译后、发布前兜底）。
# 用法: minimal-post-check.sh（源码根，accel/feature/nikki/
# adblock/nlbwmon 全关的最小版构建后运行）。逐项对应
# 2027-01-02 最小版 v1 审计 9 项改进，任一 FAIL 退出非零、
# 禁止发布。只读检查，不改任何文件。
set -uo pipefail
fail=0
ok()  { echo "MINIMAL-CHECK OK   $1"; }
bad() { echo "MINIMAL-CHECK FAIL $1" >&2; fail=$((fail+1)); }

ROOT=$(find build_dir -maxdepth 3 \( -type d -o -type l \) -name 'root-mediatek' 2>/dev/null | head -1)
[ -n "$ROOT" ] || ROOT=$(find build_dir -maxdepth 3 \( -type d -o -type l \) -name 'root-*' 2>/dev/null | head -1)
MAN=$(find bin/targets -iname '*.manifest' ! -iname Packages.manifest ! -path '*/packages/*' 2>/dev/null | head -1)
echo "=== 最小版 post 检查 rootfs=$ROOT manifest=$MAN ==="
[ -n "$ROOT" ] && [ -d "$ROOT" ] || { bad "rootfs 未找到"; echo "=== 最小版 post 检查失败 ===" >&2; exit 1; }
[ -n "$MAN" ] && [ -f "$MAN" ] || bad "manifest 未找到"

# 1. HNAT 运行时关闭：96 脚本写 hnat=0，且 mtkhqos 服务保持
#    启用（S19 链接在，负责写 hook_toggle=0；禁用服务反而
#    没人关 hook）。
S96="$ROOT/etc/uci-defaults/96-r1-no-extra-accel"
if [ -f "$S96" ] && grep -q "mtkhqos.@global\[0\].hnat='0'" "$S96" \
   && grep -q "mtkhqos.global.hnat='0'" "$S96"; then
  ok "1 HNAT 运行时关闭已写入 96 脚本（hnat=0）"
else bad "1 96 脚本缺 mtkhqos hnat=0"; fi
[ -e "$ROOT/etc/rc.d/S19mtkhqos" ] \
  && ok "1 mtkhqos 服务保持启用（S19 写 hook_toggle=0）" \
  || bad "1 mtkhqos S19 链接缺失（hook 无人关闭）"
grep -q "fastpath='disabled'" "$S96" 2>/dev/null \
  && ok "1 turboacc fastpath=disabled" || bad "1 fastpath 未禁用"

# 2. fwx 内核 hook 补丁不放回 + build.config/.config 无 fwx
#    =[ym]（=m 亦失败）。
for p in 950-fwx-nf-conn-struct-user-hook.patch \
         952-net-netfilter-shortcut-fe-hook.patch; do
  [ ! -e "target/linux/generic/hack-6.12/$p" ] \
    && ok "2 fwx hook 补丁未放回: $p" || bad "2 fwx hook 补丁仍在: $p"
done
if grep -qE '^CONFIG_PACKAGE_(fwxd|kmod-fwx[A-Za-z0-9_-]*|kmod-shortcut-fe|libfwx_common|luci-app-fwx-[A-Za-z0-9_-]*)=[ym]' .config; then
  bad "2 .config fwx/shortcut-fe 仍 =[ym]: $(grep -E '^CONFIG_PACKAGE_(fwxd|kmod-fwx[A-Za-z0-9_-]*|kmod-shortcut-fe|libfwx_common|luci-app-fwx-[A-Za-z0-9_-]*)=[ym]' .config | tr '\n' ' ')"
else ok "2 .config fwx/shortcut-fe 无 =[ym]"; fi
if [ -f "$ROOT/etc/build.config" ] && grep -qE '^CONFIG_PACKAGE_(fwxd|kmod-fwx[A-Za-z0-9_-]*|kmod-shortcut-fe|libfwx_common|luci-app-fwx-[A-Za-z0-9_-]*)=[ym]' "$ROOT/etc/build.config"; then
  bad "2 build.config fwx/shortcut-fe 仍 =[ym]"
else ok "2 build.config fwx/shortcut-fe 无 =[ym]"; fi

# 3. root 密码为空（B 基线口径）。
if grep -q '^root::' "$ROOT/etc/shadow"; then
  ok "3 root 密码为空"
else bad "3 root 密码非空: $(grep '^root:' "$ROOT/etc/shadow" | cut -d: -f1,3-)"; fi

# 4. Fanch 默认膨胀 50 包已剥（manifest 与 rootfs 包清单双查；
#    iperf3/softflowd 为显式选入，不在此列）。
ABSENT="coremark ipset libipset13 kmod-ipt-raw kmod-fs-ext4
kmod-fs-ksmbd kmod-fs-smbfs-common kmod-fs-vfat kmod-l2tp
kmod-pppol2tp kmod-nf-nathelper kmod-nf-nathelper-amanda
kmod-nf-nathelper-broadcast kmod-nf-nathelper-extra
kmod-nf-nathelper-h323 kmod-nf-nathelper-irc
kmod-nf-nathelper-netbios kmod-nf-nathelper-pptp
kmod-nf-nathelper-sane kmod-nf-nathelper-sip
kmod-nf-nathelper-snmp kmod-nf-nathelper-tftp kmod-scsi-core
kmod-usb-common kmod-usb-core kmod-usb-storage kmod-wireguard
luci-app-uhttpd luci-i18n-uhttpd-zh-cn px5g-standalone
apk-mbedtls libustream-mbedtls20201210 libmbedtls21
fwxd kmod-fwx kmod-shortcut-fe luci-app-fwx-dashboard
luci-app-nikki nikki mihomo-meta adblock-fast
luci-app-adblock-fast nlbwmon luci-app-nlbwmon
luci-app-turboacc-mtk kmod-natflow"
left=""
for p in $ABSENT; do
  if { [ -n "$MAN" ] && grep -q "^$p - " "$MAN"; } \
     || [ -e "$ROOT/lib/apk/packages/$p.list" ]; then
    left="$left $p"
  fi
done
[ -z "$left" ] && ok "4 膨胀/fwx/nikki/adblock/nlbwmon 包均不在 rootfs" \
  || bad "4 以下包仍在 rootfs:$left"
# .config 侧再查 TLS 后端（rootfs/manifest 时机差异的兜底）
if grep -qE '^CONFIG_PACKAGE_(libustream-mbedtls|apk-mbedtls)=[ym]' .config; then
  bad "4 .config TLS 后端仍是 mbedtls"
else ok "4 .config TLS 后端为 openssl（无 mbedtls）"; fi
for p in kmod-mt_wifi kmod-conninfra kmod-mediatek_hnat kmod-warp \
         switch datconf wifi-dats softflowd iperf3; do
  if [ -n "$MAN" ] && grep -q "^$p - " "$MAN"; then
    ok "4 必需件在 manifest: $p"
  else bad "4 manifest 缺必需件: $p"; fi
done

# 5. preset flow_offloading 显式 0（非 delete）。
S98="$ROOT/etc/uci-defaults/98-wr30u-runtime"
if [ -f "$S98" ] && grep -q "flow_offloading='0'" "$S98" \
   && grep -q "flow_offloading_hw='0'" "$S98" \
   && ! grep -q 'delete firewall.@defaults\[0\].flow_offloading' "$S98"; then
  ok "5 preset flow_offloading 显式 0（无 delete）"
else bad "5 preset flow_offloading 非显式 0 或仍有 delete"; fi

# 6. fwx 文本残留清净（rc.local/配置/uci-defaults；build.config
#    已在第 2 项单独查）。
residue=$(grep -rl 'fwx' "$ROOT/etc/rc.local" "$ROOT/etc/config" \
  "$ROOT/etc/uci-defaults" 2>/dev/null || true)
[ -z "$residue" ] && ok "6 rc.local/配置/uci-defaults 无 fwx 残留" \
  || bad "6 fwx 文本残留: $residue"
[ ! -e "$ROOT/usr/bin/fwx_app_init" ] \
  && ok "6 无 fwx_app_init" || bad "6 fwx_app_init 残留"

# 7. packet_steering 显式关闭。
if [ -f "$S96" ] && grep -q "packet_steering='0'" "$S96"; then
  ok "7 packet_steering=0 已写入 96 脚本"
else bad "7 96 脚本缺 packet_steering=0"; fi

# 8. uhttpd 参数回 B。
UH="$ROOT/etc/config/uhttpd"
uh_ok=1
for kv in 'option max_requests 3' 'option max_connections 100'; do
  grep -q "$kv" "$UH" 2>/dev/null || uh_ok=0
done
grep -qE 'option script_timeout[[:space:]]+60' "$UH" 2>/dev/null || uh_ok=0
grep -qE 'option network_timeout[[:space:]]+30' "$UH" 2>/dev/null || uh_ok=0
grep -qE '^[[:space:]]*list listen_https' "$UH" 2>/dev/null && uh_ok=0
[ "$uh_ok" -eq 1 ] && ok "8 uhttpd 参数已回 B（3/100/60/30，HTTPS 关）" \
  || bad "8 uhttpd 参数未回 B: $(grep -E 'max_requests|max_connections|script_timeout|network_timeout|listen_https' "$UH" 2>/dev/null | tr '\n' ';')"

# 9. 本脚本即 post 兜底；另查诊断脚本在位（最小版定位件）。
[ -x "$ROOT/usr/sbin/wr30u-diag" ] \
  && ok "9 wr30u-diag 在 rootfs" || bad "9 wr30u-diag 缺失"

[ "$fail" -eq 0 ] && echo "=== 最小版 post 检查全部通过 ===" \
  || echo "=== 最小版 post 检查失败 $fail 项，禁止发布 ===" >&2
exit "$fail"
