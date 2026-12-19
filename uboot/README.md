# U-Boot

本目录维护两套 U-Boot 的本地补丁与上游 issues 修复清单。两套均拉取上游 master 最新提交构建，产物由 `.github/workflows/build-uboot.yml` 构建并发布至 Releases。固件与变体的对应关系见仓库根目录 README 的“刷机决策”一节。

## 变体

| 套 | 源码 | 变体 | 布局 | 说明 |
| --- | --- | --- | --- | --- |
| Yuzhii0718（SP2，DHCP 增强版） | [Yuzhii0718/bl-mt798x-dhcpd](https://github.com/Yuzhii0718/bl-mt798x-dhcpd) | multi-layout | 原厂 / 112m / qwrt | 救援页面自动分配地址，中英文切换 |
| hanwckf（原版） | [hanwckf/bl-mt798x](https://github.com/hanwckf/bl-mt798x) | multi-layout | 原厂 / 112m / qwrt | 救援页面已增加中英文切换；multi-layout |

产物命名：`uboot-<套>-wr30u-multi-layout-<日期>-fip.bin`；救援页 stock 固件选择 default 档，112m 固件选择 112m 档。

## 本地补丁与 issues 修复

| 对象 | 问题 | 修复 | 上游合并后 |
| --- | --- | --- | --- |
| Yuzhii0718 PR #107（未合入） | 切换布局时旧 UBI 残留挂载、布局不预选当前档 | 本地补丁 `patches/yuzhii-pr107-layout-switch.patch` | 自动跳过 |
| hanwckf | build.sh 缺依赖时误报成功（假成功） | 改为报错退出，依赖由 workflow 装齐 | — |
| hanwckf | 救援页面纯英文 | 本地补丁 `patches/hanwckf-failsafe-i18n.patch` 增加中英文切换 | 自动跳过 |
| hanwckf #66 | 产物无校验清单 | 产物附 md5 与 sha256 清单 | — |
| hanwckf #51 | 救援页面需 DHCP | 由 Yuzhii0718 套满足 | — |

其余 issues 为其它机型适配请求或与 WR30U 无关，不予处理。
