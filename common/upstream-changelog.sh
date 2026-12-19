#!/usr/bin/env bash
# 上游更新简要摘录：供 workflow 发布说明调用，一处实现、各固件共用。
# 用法: upstream-changelog.sh <标题> <仓库URL> [分支]
# 只收集近一个月（30 天）内的重要更新，优先官方正式 Release
# （非草稿、非预发布，每版摘版本/日期/链接 + 说明前几行）；
# 官方源码没有 Releases（或近一个月无正式发布）时，改摘该分支
# 近一个月的重要提交（按关键词打分，最多 5 条）；再无则如实写
# 无正式发布。获取失败只注明，永远 exit 0，抓不到不能挡固件发布。
set -u

TITLE="${1:-上游}"
REPO_URL="${2:-}"
BRANCH="${3:-}"
SLUG="${REPO_URL#https://github.com/}"
SLUG="${SLUG#http://github.com/}"
SLUG="${SLUG%.git}"
SLUG="${SLUG%/}"

case "$SLUG" in
  */*) ;;
  *) echo "- $TITLE 更新：见 $REPO_URL"; echo; exit 0 ;;
esac
if ! command -v gh > /dev/null 2>&1 || ! command -v python3 > /dev/null 2>&1; then
  echo "- [$TITLE]($REPO_URL) 近一个月更新：见 [Releases](https://github.com/$SLUG/releases)"
  echo
  exit 0
fi

TITLE="$TITLE" REPO_URL="$REPO_URL" SLUG="$SLUG" BRANCH="$BRANCH" python3 - <<'PY'
import json, os, re, subprocess, sys
from datetime import datetime, timedelta, timezone

title = os.environ["TITLE"]
repo = os.environ["REPO_URL"]
slug = os.environ["SLUG"]
branch = os.environ.get("BRANCH", "")

now_env = os.environ.get("WR30U_CHANGELOG_NOW")
now = datetime.fromisoformat(now_env) if now_env else datetime.now(timezone.utc)
cutoff = now - timedelta(days=30)


def gh_api(path):
    """调 gh api，失败返回 None（不挡发布）。"""
    try:
        out = subprocess.run(
            ["gh", "api", path], capture_output=True, text=True, timeout=30
        )
    except Exception:
        return None
    if out.returncode != 0:
        return None
    try:
        return json.loads(out.stdout)
    except Exception:
        return None


def parse_date(value):
    try:
        return datetime.fromisoformat(value.replace("Z", "+00:00"))
    except Exception:
        return None


# 1) 优先近一个月官方正式 Release
releases = gh_api(f"repos/{slug}/releases?per_page=20")
if isinstance(releases, list):
    recent = []
    for r in releases:
        if r.get("draft") or r.get("prerelease"):
            continue
        published = parse_date(r.get("published_at") or "")
        if published and published >= cutoff:
            recent.append((published, r))
    recent.sort(key=lambda x: x[0], reverse=True)
    if recent:
        print(f"- [{title}]({repo}) 近一个月官方发布 {len(recent)} 版：")
        for published, r in recent[:5]:
            tag = r.get("tag_name", "")
            name = r.get("name") or ""
            label = f"{tag}（{name}）" if name and name != tag else tag
            print(f"  - [{label}]({r.get('html_url', '')})（{published.date()}）")
            lines = []
            for line in (r.get("body") or "").splitlines():
                line = re.sub(r"!\[[^]]*\]\([^)]*\)", "", line).strip()
                if not line or line.startswith("#") or re.fullmatch(r"-{3,}", line) \
                        or re.fullmatch(r"\|[-: |]+\|", line):
                    continue
                lines.append(line)
                if len(lines) >= 3:
                    break
            excerpt = " ".join(lines)[:300]
            if excerpt:
                print(f"    > {excerpt}")
        if len(recent) > 5:
            print(f"  - 其余 {len(recent) - 5} 版见 [Releases](https://github.com/{slug}/releases)")
        print()
        sys.exit(0)

# 2) 无 Releases / 近一个月无正式发布：改摘近一个月重要提交。
#    先按编译分支取，分支在上游不存在（如 fanchmwrt 官方仓）则退默认分支。
since = cutoff.strftime("%Y-%m-%dT%H:%M:%SZ")
commits = None
if branch:
    commits = gh_api(
        f"repos/{slug}/commits?per_page=100&since={since}&sha={branch}"
    )
if not isinstance(commits, list):
    commits = gh_api(f"repos/{slug}/commits?per_page=100&since={since}")
if not isinstance(commits, list):
    print(f"- [{title}]({repo}) 近一个月更新：获取失败，见 [Releases](https://github.com/{slug}/releases)")
    print()
    sys.exit(0)

# 重要提交打分：与 WR30U/无线/加速/内核/安全直接相关的权重高，
# 纯文档/翻译/CI 不摘。分>0 才算重要。
KEYWORDS = [
    (5, r"wr30u|mt7981|filogic"),
    (4, r"mt_wifi|mt76|hnat|\bwed\b|warp|natflow|fwx"),
    (3, r"wifi|wireless|kernel|security|cve|crash|panic"),
    (2, r"\bfix\b|bugfix|hotfix|upgrade|bump|add support|luci|nikki|mihomo"),
    (1, r"\bupdate\b|\badd\b|improve|optimize|driver"),
]
SKIP = re.compile(
    r"^(merge\b|docs?[:(\s]|readme|typo|i18n|translation|ci[:(\s]|\.github)",
    re.IGNORECASE,
)

scored = []
for c in commits:
    commit = c.get("commit") or {}
    subject = ((commit.get("message") or "").splitlines() or [""])[0].strip()
    if not subject or SKIP.search(subject):
        continue
    date = parse_date(((commit.get("author") or {}).get("date")) or "")
    if not date or date < cutoff:
        continue
    low = subject.lower()
    score = sum(w for w, pat in KEYWORDS if re.search(pat, low))
    if score > 0:
        scored.append((score, date, subject, c))

if not scored:
    print(f"- [{title}]({repo}) 近一个月无正式发布，也无重要提交。")
    print()
    sys.exit(0)

scored.sort(key=lambda x: (x[0], x[1]), reverse=True)
top = sorted(scored[:5], key=lambda x: x[1], reverse=True)
print(f"- [{title}]({repo}) 近一个月无正式发布，重要提交摘录：")
for _score, date, subject, c in top:
    sha = (c.get("sha") or "")[:7]
    url = c.get("html_url", "")
    subject = subject.replace("|", "/")[:120]
    print(f"  - [{sha}]({url}) {subject}（{date.date()}）")
print()
PY
# 抓取失败也不挡发布
exit 0
