# WR30U Cloudbuilder · testing

未测试构建分支。`main` 仅保留已真机验证可正常运行的版本；全部未经真机测试的固件、U-Boot 与改动都在本分支，产物以 prerelease 发布，真机验证通过后才合入 `main`。

通用说明（适用范围、写入流程、初始配置、常见问题）见 `main` 分支 README，本文件只记录与 `main` 的差异，不重复描述。

## 与 main 的差异

- 未测试闭源固件三套：`fanchmwrt-closed`、`x-wrt-closed`、`openwrt-closed`（真机测试无法启动或未测完），另含 `immortalwrt-24.10-closed`。目录在 `firmwares/<固件>/closed/`，workflow 下拉可选，`all` 为八套。
- `fanchmwrt-open` 当前真机状态复现：界面与统计 overlay（`firmwares/fanchmwrt/open/overlay/`，含仪表板锚点与列表、nlbwmon 统计控制器、终端排序、概览锚定与 DHCP 区块顺序、主机名联动、Nikki 规则脚本、软件源混源与保留清单）、nlbwmon 默认开、iperf3 与 softflowd、闲置包精简、禁用启动项、硬件加速关闭（PPE/WED 计数异常，统计准确与内存余量优先）。个人配置（账号、密码、订阅、设备 MAC）不入仓库，刷机后以配置备份恢复。
- U-Boot 直刷修复：产物校验增加 sysupgrade tar 结构与分区容量断言；stock 布局刷机顺序为先 `initramfs-factory.ubi` 进入系统、再刷 `sysupgrade.bin`（旧 U-Boot 救援页直刷 sysupgrade 写入不可靠）；`initramfs-kernel.bin` 经 sysupgrade 加载同样写入闪存，不是临时启动。
- 测试编译触发：改动 `.github/testing-build/fanchmwrt-open` 触发单套固件测试编译，改动 `.github/testing-build/uboot` 触发两套 U-Boot 测试编译，均为 prerelease。

## 状态

本分支全部产物未经真机验证，编译成功不等于可刷。刷机前先完成全分区与配置备份，刷机由使用者亲手执行。
