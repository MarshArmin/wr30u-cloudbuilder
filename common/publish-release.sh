#!/usr/bin/env bash
# Release 生命周期（P0）：统一发布与补编并入。
# 用法: publish-release.sh <artifacts目录> <触发方式> <build结果>
# 环境: GH_TOKEN, RELEASE_TAG（补编目标，空=新建）, REPLACE_EXISTING,
#       GITHUB_REPOSITORY, GITHUB_SHA
#
# 规则:
# - 新建: tag=wr30u-all-<日期>（多套）或 <固件>-wr30u-<日期>（单套，
#   保持既有命名）；每套上传 sysupgrade+initramfs+sha256sums+
#   <固件>-build-report.json（批次身份与校验依据）。
# - 补编: RELEASE_TAG 指向既有 Release。先下载其中 build-report，
#   逐套校验：同套已存在且未开 REPLACE_EXISTING -> 阻断；
#   开关组合 opts 与既有批次不一致 -> 阻断；布局/源码仓库/分支
#   与同套既有记录不一致 -> 阻断。仓库 SHA/上游 SHA/配置哈希
#   记录在报告中，补编允许因修复而变化，但必须显式 REPLACE
#   才能覆盖同套，禁止不同批次产物被静默合并。
# - 发布前每套 artifact 必须过 verify-artifacts.sh（含 sha256 -c），
#   未通过验证的产物不进 Release。
set -euo pipefail

ART="${1:-artifacts}"
TRIGGER="${2:-手动}"
BUILD_RESULT="${3:-success}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

mapfile -t METAS < <(find "$ART" -name meta.tsv | sort)
[ "${#METAS[@]}" -gt 0 ] || { echo "ERROR: build 未产出任何固件产物，不发布空 Release。" >&2; exit 1; }
if [ -n "${RELEASE_TAG:-}" ] && [ -n "${NEW_RELEASE_TAG:-}" ]; then
  echo "ERROR: release_tag（补编并入）与 new_release_tag（新建）互斥" >&2; exit 1
fi

# 发布前逐套验证（单一事实来源）
declare -A NEW_REPORT=()
ASSETS=()
for m in "${METAS[@]}"; do
  dir=$(dirname "$m")
  label=$(cut -f1 "$m"); layout=$(cut -f4 "$m")
  bash "$SCRIPT_DIR/verify-artifacts.sh" artifact "$dir" "$layout" >/dev/null
  [ -f "$dir/$label-build-report.json" ] || { echo "ERROR: $label 缺 $label-build-report.json" >&2; exit 1; }
  NEW_REPORT[$label]="$dir/$label-build-report.json"
  while IFS= read -r f; do ASSETS+=("$f"); done < <(
    find "$dir" -maxdepth 1 -type f \( -iname '*wr30u*sysupgrade*' \
      -o -iname '*wr30u*initramfs*' -o -iname '*.sha256sums' \
      -o -name '*-build-report.json' \) | sort)
done
echo "待发布 ${#METAS[@]} 套、${#ASSETS[@]} 个资产，验证全部通过"

json_get() { python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(d.get(sys.argv[2],""))' "$1" "$2"; }

if [ -n "${RELEASE_TAG:-}" ]; then
  TAG="$RELEASE_TAG"
  gh release view "$TAG" --repo "$GITHUB_REPOSITORY" >/dev/null \
    || { echo "ERROR: 补编目标 Release 不存在: $TAG" >&2; exit 1; }
  TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
  gh release download "$TAG" --repo "$GITHUB_REPOSITORY" \
    --pattern '*-build-report.json' --dir "$TMP" 2>/dev/null || true
  for label in "${!NEW_REPORT[@]}"; do
    new="${NEW_REPORT[$label]}"
    old="$TMP/$label-build-report.json"
    if [ -f "$old" ]; then
      if [ "${REPLACE_EXISTING:-false}" != "true" ]; then
        echo "ERROR: $label 已在 Release $TAG 中，未开 replace_existing，拒绝覆盖" >&2; exit 1
      fi
      for k in layout source_repo branch opts; do
        [ "$(json_get "$old" "$k")" = "$(json_get "$new" "$k")" ] \
          || { echo "ERROR: $label 补编 $k 与既有批次不一致，拒绝合并" >&2; exit 1; }
      done
      echo "补编替换 $label：旧 repo=$(json_get "$old" repo_sha) upstream=$(json_get "$old" upstream_sha) config=$(json_get "$old" config_hash)"
      echo "补编替换 $label：新 repo=$(json_get "$new" repo_sha) upstream=$(json_get "$new" upstream_sha) config=$(json_get "$new" config_hash)"
    else
      # 新套并入：与任一既有套的 opts 必须一致（同批次开关）
      for any in "$TMP"/*-build-report.json; do
        [ -e "$any" ] || break
        [ "$(json_get "$any" opts)" = "$(json_get "$new" opts)" ] \
          || { echo "ERROR: $label 开关组合与既有批次不一致，拒绝合并" >&2; exit 1; }
        break
      done
      echo "补编新增 $label 并入 $TAG"
    fi
  done
  gh release upload "$TAG" "${ASSETS[@]}" --repo "$GITHUB_REPOSITORY" --clobber
  # 说明追加补编记录（保留原三段说明，不重写历史）
  gh release view "$TAG" --repo "$GITHUB_REPOSITORY" --json body -q .body > "$TMP/notes.md"
  {
    echo; echo "## 补编记录（$(date +%Y-%m-%d\ %H:%M)）"; echo
    for label in "${!NEW_REPORT[@]}"; do
      r="${NEW_REPORT[$label]}"
      echo "- $label：repo \`$(json_get "$r" repo_sha)\`，上游 \`$(json_get "$r" upstream_sha)\`，配置哈希 \`$(json_get "$r" config_hash)\`，布局 $(json_get "$r" layout)"
    done
  } >> "$TMP/notes.md"
  gh release edit "$TAG" --repo "$GITHUB_REPOSITORY" --notes-file "$TMP/notes.md"
  echo "补编已并入 Release $TAG"
else
  bash "$SCRIPT_DIR/release-notes.sh" "$ART" "$TRIGGER" "$BUILD_RESULT" > /tmp/release-notes.md
  DATE=$(date +%Y%m%d-%H%M)
  if [ "${#METAS[@]}" -gt 1 ]; then
    TAG="wr30u-all-$DATE"; TITLE="WR30U 云编译固件 · $DATE"
  else
    FW=$(cut -f1 "${METAS[0]}"); LAYOUT=$(cut -f4 "${METAS[0]}")
    TAG="$FW-wr30u-$DATE"; TITLE="$FW · WR30U · $LAYOUT · $DATE"
  fi
  EXTRA=()
  if [ -n "${NEW_RELEASE_TAG:-}" ]; then
    case "$NEW_RELEASE_TAG" in *[!A-Za-z0-9._-]*|'') echo "ERROR: new_release_tag 非法: $NEW_RELEASE_TAG" >&2; exit 1;; esac
    if gh release view "$NEW_RELEASE_TAG" --repo "$GITHUB_REPOSITORY" >/dev/null 2>&1; then
      echo "ERROR: 指定新 Release 已存在，拒绝覆盖: $NEW_RELEASE_TAG" >&2; exit 1
    fi
    TAG="$NEW_RELEASE_TAG"; TITLE="$TITLE（测试）"; EXTRA=(--prerelease --latest=false)
  fi
  # 不完整批次先作 prerelease 不抢 Latest；tag 钉构建提交防脱节
  if [ "${#METAS[@]}" -lt "${EXPECTED_COUNT:-1}" ]; then
    EXTRA=(--prerelease --latest=false)
    TITLE="$TITLE（${#METAS[@]}/${EXPECTED_COUNT}套）"
  fi
  gh release create "$TAG" "${ASSETS[@]}" --repo "$GITHUB_REPOSITORY" \
    --target "${GITHUB_SHA:-main}" \
    --title "$TITLE" --notes-file /tmp/release-notes.md "${EXTRA[@]}"
  echo "已创建 Release $TAG"
fi
gh release edit toolchain-cache --repo "$GITHUB_REPOSITORY" --prerelease 2>/dev/null || true
