#!/usr/bin/env bash
# 共用补包：确保清单包在源码树里可见（在源码根目录、feeds install 后运行）
# 用法: bash ensure-packages.sh [feed-branch]
#   feed-branch 与源码线对齐：25.12/X-Wrt 用 master，24.10 用 openwrt-24.10。
#
# 背景：./scripts/feeds install -a 在 package/feeds/<feed>/<分类>/<包> 建的是
# 符号链接，find -type d 查不到，必须按 -name 查或直接测 Makefile 存在。
# 检测顺序：feeds 已有就不动（避免重复包定义）；缺的才从官方
# openwrt/packages、openwrt/luci 稀疏克隆对应目录到 package/cloudbuilder-extra/，
# luci-app-arpbind 上游 luci 没有时再试 immortalwrt/luci。
set -euo pipefail
. "$(dirname "$0")/lib.sh"

BRANCH="${1:-master}"

# 清单：包名 -> 来源仓库相对路径（packages / luci / immortal-luci）
pkg_path() {
  case "$1" in
    adblock-fast)          echo "packages net/adblock-fast" ;;
    nlbwmon)               echo "packages net/nlbwmon" ;;
    etherwake)             echo "packages net/etherwake" ;;
    yq)                    echo "packages utils/yq" ;;
    luci-app-adblock-fast) echo "luci applications/luci-app-adblock-fast" ;;
    luci-app-nlbwmon)      echo "luci applications/luci-app-nlbwmon" ;;
    luci-app-wol)          echo "luci applications/luci-app-wol" ;;
    luci-app-arpbind)      echo "immortal-luci applications/luci-app-arpbind" ;;
    *) return 1 ;;
  esac
}
# 只补开着的可选功能的包（开关见 lib.sh）
PACKAGES=""
is_on "$WITH_ADBLOCK" && PACKAGES="$PACKAGES adblock-fast luci-app-adblock-fast"
is_on "$WITH_NLBWMON" && PACKAGES="$PACKAGES nlbwmon luci-app-nlbwmon"
is_on "$WITH_ARPBIND" && PACKAGES="$PACKAGES luci-app-arpbind"
is_on "$WITH_WOL" && PACKAGES="$PACKAGES luci-app-wol etherwake"
is_on "$WITH_NIKKI" && PACKAGES="$PACKAGES yq"
PACKAGES="${PACKAGES# }"
echo "ensure-packages 清单（按开关）: ${PACKAGES:-（无）}"

have_pkg() {
  local name="$1" d
  for d in package/feeds/*/*/"$name" package/feeds/*/"$name" \
           package/"$name" package/*/"$name" package/cloudbuilder-extra/"$name"; do
    [ -e "$d/Makefile" ] && return 0
  done
  return 1
}

repo_url() {
  case "$1" in
    packages)      echo "https://github.com/openwrt/packages.git" ;;
    luci)          echo "https://github.com/openwrt/luci.git" ;;
    immortal-luci) echo "https://github.com/immortalwrt/luci.git" ;;
  esac
}

# 从指定仓库稀疏克隆缺失包；分支不存在时回退 master
fetch_missing() {
  local repo="$1" branch="${2:-$BRANCH}" tmp paths="" name kind path
  for name in $PACKAGES; do
    read -r kind path <<<"$(pkg_path "$name")"
    [ "$kind" = "$repo" ] || continue
    have_pkg "$name" || paths="$paths $path"
  done
  [ -n "$paths" ] || return 0
  echo "feeds 缺包，从 $repo ($branch) 补:$paths"
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' RETURN
  if ! git clone --depth 1 -b "$branch" --filter=blob:none --sparse \
        "$(repo_url "$repo")" "$tmp/repo" 2>/dev/null; then
    echo "分支 $branch 克隆失败，回退 master: $repo" >&2
    git clone --depth 1 -b master --filter=blob:none --sparse \
      "$(repo_url "$repo")" "$tmp/repo"
  fi
  # shellcheck disable=SC2086
  git -C "$tmp/repo" sparse-checkout set $paths
  mkdir -p package/cloudbuilder-extra
  for path in $paths; do
    name=$(basename "$path")
    if [ -e "$tmp/repo/$path/Makefile" ]; then
      rm -rf "package/cloudbuilder-extra/$name"
      cp -r "$tmp/repo/$path" "package/cloudbuilder-extra/$name"
      # 拷出 feeds 后相对 include 断裂，改绝对路径
      sed -i 's|include ../../luci.mk|include $(TOPDIR)/feeds/luci/luci.mk|; s|include ../../lang/golang/golang-package.mk|include $(TOPDIR)/feeds/packages/lang/golang/golang-package.mk|' "package/cloudbuilder-extra/$name/Makefile"
      echo "已补 $name -> package/cloudbuilder-extra/$name"
    else
      echo "WARN: $repo 里也没有 $path" >&2
    fi
  done
  rm -rf "$tmp"
}

for repo in packages luci immortal-luci; do
  fetch_missing "$repo" "$BRANCH"
  # 旧分支没有 adblock-fast 等新包时，用 24.10 版补齐
  [ "$BRANCH" = "openwrt-24.10" ] || fetch_missing "$repo" openwrt-24.10
done

fail=0
for name in $PACKAGES; do
  if have_pkg "$name"; then
    echo "OK $name"
  else
    echo "ERROR: 补完仍缺包 $name" >&2; fail=1
  fi
done
[ "$fail" -eq 0 ] || exit 1
rm -rf tmp/.packageinfo tmp/info 2>/dev/null || true
echo "ensure-packages 全部通过 (branch=$BRANCH)"
