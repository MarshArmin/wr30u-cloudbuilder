# WR30U Cloudbuilder · testing

未测试构建分支。`main` 仅保留已真机验证可正常运行的版本；全部未经真机测试的固件、U-Boot 与改动都在本分支，产物以 prerelease 发布，真机验证通过后才合入 `main`。

通用说明（适用范围、写入流程、初始配置、常见问题）见 `main` 分支 README，本文件只记录与 `main` 的差异，不重复描述。

## 与 main 的差异

- 未测试闭源固件三套：`fanchmwrt-closed`、`x-wrt-closed`、`openwrt-closed`（真机测试无法启动或未测完），另含 `immortalwrt-24.10-closed`。目录在 `firmwares/<固件>/closed/`，workflow 下拉可选，`all` 为八套。
- `fanchmwrt-open` 当前真机状态复现：界面与统计 overlay（`firmwares/fanchmwrt/open/overlay/`，含仪表板锚点与列表、nlbwmon 统计控制器、终端排序、概览锚定与 DHCP 区块顺序、主机名联动、Nikki 规则脚本、软件源混源与保留清单）、nlbwmon 默认开、iperf3 与 softflowd、闲置包精简、禁用启动项、硬件加速关闭（PPE/WED 计数异常，统计准确与内存余量优先）。个人配置（账号、密码、订阅、设备 MAC）不入仓库，刷机后以配置备份恢复。
- U-Boot 直刷修复：产物校验增加 sysupgrade tar 结构与分区容量断言；stock 布局刷机顺序为先 `initramfs-factory.ubi` 进入系统、再刷 `sysupgrade.bin`（旧 U-Boot 救援页直刷 sysupgrade 写入不可靠）；`initramfs-kernel.bin` 经 sysupgrade 加载同样写入闪存，不是临时启动。
- 测试编译触发：改动 `.github/testing-build/fanchmwrt-open` 触发单套固件测试编译，改动 `.github/testing-build/fanchmwrt-closed-minimal` 触发闭源最小版测试编译（硬件加速、fwx、Nikki、去广告、流量统计全关），改动 `.github/testing-build/uboot` 触发两套 U-Boot 测试编译，均为 prerelease。

## 状态

本分支全部产物未经真机验证，编译成功不等于可刷。刷机前先完成全分区与配置备份，刷机由使用者亲手执行。

## 真机改动同步说明（2026-12-27）

- 仪表板实时流量计数改用 `%.0f` 格式化，累计计数超过 2GB 后不再溢出报错。
- nlbwmon netlink 缓冲扩至 2MB 并预置 `net.core.rmem_max=4194304`，连接量大时转储不再溢出丢账；统计周期为每日一档（通用锚点日期），`local_network` 只含私有网段，使用公网 IPv6 前缀统计时需自行加入该前缀。带宽监控配置页不要点保存，表单会丢弃 CIDR 网段。
- Nikki 通用 mixin 预置于 overlay：国内直连走 MetaCubeX cn 域名/IP 规则集自动更新，微信等功能域名强制直连。个人域名、订阅与局域网免认证（skip-auth-prefixes）不入仓；访客 SSID 与 LAN 同网段时仅客户端隔离不能阻止访客使用免认证代理端口，启用前须先做网段隔离。
- QUIC 快速拒绝为模板文件 `15-block-quic.nft.example`，填入代理设备地址并改名为 `.nft` 后 `fw4 reload` 生效；不改名不加载。
- adblock-fast 功能域名白名单（拼多多/支付宝 SDK/抖音）由首次启动预置写入 `/etc/config/adblock-fast`，已在 sysupgrade 保留清单内。
- Nikki `fast_reload` 已预置开启，真机热重载路径尚未实测，配置不生效时先关闭此项排查。
- 无线 SSID/加密为个人配置不入仓；IoT SSID 客户端隔离关闭、访客 SSID 隔离开启，恢复配置时核对。
