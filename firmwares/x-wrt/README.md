# x-wrt

两版均为 X-Wrt 官方 master 滚动分支（构建时拉取最新提交）、natflow 特色。目录与产物名一一对应，每版固定四件：`source.env`、`config`、`diy-part1.sh`、`diy-part2.sh`。

| 目录 | 产物名 | 驱动/加速 | 布局 |
| --- | --- | --- | --- |
| `open/` | x-wrt-open | 开源 mt76，natflow | 112m-nmbm |
| `closed/` | x-wrt-closed | 闭源 mt_wifi/HNAT/WARP（经 `common/closed-transplant.sh` 移植），natflow | stock |

workflow 选法见根 README 八套对照表。
