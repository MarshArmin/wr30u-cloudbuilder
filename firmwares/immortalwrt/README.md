# immortalwrt

两版：25.12 与 24.10 两个上游版本，均为闭源版。闭源源码取自 chasey-dev、padavanonly 的专用闭源仓库，不再另编同款开源版。目录与产物名一一对应，每版固定四件：`source.env`（上游源码定义）、`config`（构建配置）、`diy-part1.sh` / `diy-part2.sh`（构建前后定制）。

| 目录 | 产物名 | 上游 | 驱动/加速 | 布局 |
| --- | --- | --- | --- | --- |
| `25.12-closed/` | immortalwrt-25.12-closed | chasey-dev ImmortalWrt 25.12 滚动分支 | 闭源 mt_wifi，HNAT/WARP | stock |
| `24.10-closed/` | immortalwrt-24.10-closed | padavanonly ImmortalWrt 2410 滚动分支 | 闭源 mt_wifi，HNAT/WARP | stock |

构建时均拉取对应分支最新提交。workflow 选法见根 README 八套对照表。
