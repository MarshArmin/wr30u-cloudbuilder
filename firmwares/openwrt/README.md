# openwrt

两版均为 OpenWrt 官方 openwrt-25.12 滚动分支（构建时拉取最新提交）、stock 布局。目录与产物名一一对应，每版固定四件：`source.env`、`config`、`diy-part1.sh`、`diy-part2.sh`。

| 目录 | 产物名 | 驱动/加速 |
| --- | --- | --- |
| `open/` | openwrt-open | 开源 mt76，flow offload |
| `closed/` | openwrt-closed | 闭源 mt_wifi/HNAT/WARP，经 `common/closed-transplant.sh` 移植 |

workflow 选法见根 README 八套对照表。
