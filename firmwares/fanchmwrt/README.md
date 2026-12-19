# fanchmwrt

两版均为 FanchmWrt 官方整棵源码（构建时自动选取最新正式版分支）、stock 布局、fwx 原生，区别只在无线驱动与硬件加速。目录与产物名一一对应，每版固定四件：`source.env`、`config`、`diy-part1.sh`、`diy-part2.sh`。

| 目录 | 产物名 | 驱动/加速 |
| --- | --- | --- |
| `closed/` | fanchmwrt-closed | 闭源 mt_wifi/HNAT/WARP，由 diy-part1 经 `common/closed-transplant.sh` 从 chasey-dev 25.12 移植 |
| `open/` | fanchmwrt-open | 开源 mt76 + flow offload，与官方发布固件一致 |

workflow 选法见根 README 八套对照表。
