#!/usr/bin/env bash
# 汇总 Release 说明，固定三段：
# 1. 本地补丁与改动、版本与关键组件（合并）
# 2. 各固件近一个月更新项
# 3. 文件表（合并列；产物为主文件、initramfs 临时启动镜像与各套一个 sha256sums）
# 用法: release-notes.sh <artifacts目录> <触发方式> <build结果>
set -euo pipefail

ART="${1:-artifacts}"
TRIGGER="${2:-手动}"
BUILD_RESULT="${3:-success}"
# 固件固定顺序（与 workflow 下拉/README 一致）；不在表里的排最后
ORDER="immortalwrt-25.12-closed immortalwrt-24.10-closed fanchmwrt-closed fanchmwrt-open x-wrt-open x-wrt-closed openwrt-open openwrt-closed"

# 收集各套 meta.tsv，按 ORDER 排序
METAS=$(find "$ART" -name meta.tsv | sort)
[ -n "$METAS" ] || { echo "ERROR: 没有可发布的固件产物" >&2; exit 1; }
sorted_metas() {
  for label in $ORDER; do
    for m in $METAS; do
      [ "$(cut -f1 "$m")" = "$label" ] && echo "$m"
    done
  done
  for m in $METAS; do
    case " $ORDER " in *" $(cut -f1 "$m") "*) ;; *) echo "$m" ;; esac
  done
}
SORTED=$(sorted_metas)

echo "$TRIGGER · $(date +%Y-%m-%d)"
echo
if [ "$BUILD_RESULT" = "failure" ]; then
  echo "> 部分固件编译失败，本 Release 只含编译成功的固件。"
  echo
fi

# 第一段：本地补丁与改动、版本与关键组件合并写
echo "## 本地补丁与改动、版本与关键组件"
echo
echo "- 本地改动：默认精简非必要组件，预置默认地址与特色主题、中文界面、硬件加速、Nikki、zram 与 adblock-fast；首次启动关闭 WAN 的 IPv6 子接口以避免 wan_6 死循环，zram 设为 128 MB、lz4 压缩，并缓存 Nikki 版本查询结果。各改动均可由构建开关关闭，关闭时恢复上游默认行为。"
# 本地补丁自动列出：common/patches/*.patch 的「本地说明」行（无则用 Subject）
PATCH_DIR="$(cd "$(dirname "$0")" && pwd)/patches"
if ls "$PATCH_DIR"/*.patch >/dev/null 2>&1; then
  for pf in "$PATCH_DIR"/*.patch; do
    desc=$(sed -n 's/^本地说明:[[:space:]]*//p' "$pf" | head -1)
    [ -n "$desc" ] || desc=$(sed -n 's/^Subject:[[:space:]]*\[PATCH\][[:space:]]*//p' "$pf" | head -1)
    echo "- 本地补丁 \`$(basename "$pf")\`：$desc"
  done
fi
echo
echo "$SORTED" | while read -r m; do
  cat "$(dirname "$m")/version.md"
done

# 第二段：各固件近一个月更新项
echo "## 各固件近一个月更新项"
echo
echo "$SORTED" | while read -r m; do
  echo "### $(cut -f1 "$m")"
  echo
  cat "$(dirname "$m")/changelog.md"
done

# 第三段：文件表合并列。Release 产物为各套主文件（sysupgrade）、
# initramfs 临时启动镜像与各套一个 sha256sums，不发布 manifest/build.config。
echo "## 文件"
echo
echo "| 固件 | 主文件（写入固化） | 大小 | initramfs 镜像 | 大小 | 校验文件 |"
echo "|---|---|---|---|---|---|"
echo "$SORTED" | while read -r m; do
  IFS="$(printf '\t')" read -r label file size initramfs isize sums < "$(dirname "$m")/file.tsv"
  echo "| $label | \`$file\` | $size | \`$initramfs\` | $isize | \`$sums\` |"
done
echo
echo "主文件为 sysupgrade，写入闪存固化；initramfs 为精简镜像（不带 Nikki 与 adblock-fast）。注意两种用法不同：initramfs-factory.ubi 在 U-Boot 救援页面上传会写入闪存、重启后仍是该系统（配置不持久）；initramfs-kernel.bin 在运行系统中用 sysupgrade 加载才只进内存、重启回到原系统。验证前先确认所用方式并备好恢复包。下载后在同一目录执行 \`sha256sum -c <校验文件>\` 验证。"
