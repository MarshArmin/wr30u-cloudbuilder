# common

## 编译开关

全部本地改动均设为开关，定义于 `lib.sh`（单一事实来源），关闭后恢复上游默认行为。

默认开启：精简、预置默认地址与特色主题、中文、硬件加速、fwx（仅 fanchmwrt）、Nikki、zram、去广告（adblock-fast）、编译缓存。

默认关闭：流量统计（nlbwmon；HNAT 下统计可能不完整）、IP/MAC 绑定、网络唤醒。

zram 与去广告默认开启：zram 内核模块无法在线安装（与固件内核的版本校验及结构体不匹配），只能随固件构建；adblock-fast 选用轻量列表时可在 256 MB 内存下与 Nikki 共存。

## 首次启动预置

`preset.sh` 除默认地址与主题外，写入首次启动脚本执行以下运行时修正：关闭 WAN 的 IPv6 子接口（`network.wan.ipv6=0`，避免 `wan_6` 死循环占满 CPU，独立的 `wan6` 前缀委派不受影响）；zram 设为内存的 50%、lz4 压缩；关闭无 USB 条件下无实际用途的自启服务。关闭预置开关即不写入该脚本，恢复上游默认。

## 约定

- 脚本使用 `set -euo pipefail`，失败立即报错；断言不通过即停止构建，不产出半成品。
- config 中每个符号只出现一次；同值常量只保留一项。
- Release 说明固定三段：本地补丁与改动、版本与关键组件合并写；各固件近一个月更新项；文件表合并列。产物为各套主文件（sysupgrade，写入固化）、initramfs 精简临时启动镜像（不带 Nikki 与 adblock-fast）与一个 `sha256sums` 校验文件，不发布 manifest/build.config。
