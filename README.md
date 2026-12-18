# WR30U Cloudbuilder

小米 WR30U 的固件与 U-Boot 云端构建仓库：八套固件、两套 U-Boot，全部由本仓库从上游源码自主构建，每月自动发布一次。

> English: Automated cloud builds of eight firmware variants and two U-Boot variants for the Xiaomi WR30U router, rebuilt monthly from the latest upstream sources.

## 适用范围

- 设备：小米 WR30U（MT7981B、256 MB 内存、128 MB NAND、WiFi 6 AX3000、4 个千兆网口、无 USB）。
- 八套固件的差异见下表，本仓库不作推荐。
- 全部产物均从上游源码构建，不使用第三方预编译包；不预置任何账号、WiFi 密码或订阅地址，刷入后由使用者自行配置。

> **警告：** 不同分区布局的固件不可混刷。操作风险由操作者自行承担。

## 固件对比（八套）

命名统一：产物名 `<固件>-<版本>`，`closed` 为闭源 mt_wifi 版，`open` 为开源 mt76 版；immortalwrt 另按上游版本分 25.12/24.10。目录与产物一一对应：`firmwares/<固件>/<版本>/`。immortalwrt 闭源版取自 chasey-dev、padavanonly 的专用闭源仓库，不再另编同款开源版；fanchmwrt、x-wrt、openwrt 的闭源版为本仓库移植，保留其开源原生版。

| # | 产物名 | 目录 | 上游 | 驱动/加速 | 布局 | workflow 下拉选 |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | immortalwrt-25.12-closed | `firmwares/immortalwrt/25.12-closed/` | chasey-dev ImmortalWrt 25.12 滚动分支 | 闭源 mt_wifi，HNAT/WARP | stock | immortalwrt-25.12-closed |
| 2 | immortalwrt-24.10-closed | `firmwares/immortalwrt/24.10-closed/` | padavanonly ImmortalWrt 2410 滚动分支 | 闭源 mt_wifi，HNAT/WARP | stock | immortalwrt-24.10-closed |
| 3 | fanchmwrt-closed | `firmwares/fanchmwrt/closed/` | FanchmWrt 最新正式版（自动选取）+ 闭源移植 | 闭源 mt_wifi，HNAT/WARP，fwx | stock | fanchmwrt-closed |
| 4 | fanchmwrt-open | `firmwares/fanchmwrt/open/` | FanchmWrt 最新正式版（自动选取） | 开源 mt76，flow offload，fwx | stock | fanchmwrt-open |
| 5 | x-wrt-open | `firmwares/x-wrt/open/` | X-Wrt master 滚动分支 | 开源 mt76，natflow | 112m-nmbm | x-wrt-open |
| 6 | x-wrt-closed | `firmwares/x-wrt/closed/` | X-Wrt master + 闭源移植 | 闭源 mt_wifi，HNAT/WARP，natflow | stock | x-wrt-closed |
| 7 | openwrt-open | `firmwares/openwrt/open/` | OpenWrt 官方 openwrt-25.12 滚动分支 | 开源 mt76，flow offload | stock | openwrt-open |
| 8 | openwrt-closed | `firmwares/openwrt/closed/` | OpenWrt 官方 openwrt-25.12 + 闭源移植 | 闭源 mt_wifi，HNAT/WARP | stock | openwrt-closed |

共同点：八套均预装 Nikki、adblock-fast、zram、中文界面与各固件特色主题，默认精简非必要组件，root 初始密码为空。各插件的开关与默认值见 `common/README.md`。确切上游版本与内核版本以对应 Release 说明为准（滚动分支每次构建取最新提交）。

## 固件与 U-Boot 的对应关系

先选固件，再按固件的布局选择 U-Boot，不得反序、不得混用。

| 固件布局 | 对应固件 | 应写入的 U-Boot |
| --- | --- | --- |
| stock | 除 x-wrt 开源版外的七套 | Yuzhii0718 multi-layout 变体（或 hanwckf multi-layout），救援页选择 default 档 |
| 112m-nmbm | x-wrt | Yuzhii0718 multi-layout 变体（或 hanwckf multi-layout），救援页选择 112m 档 |

## 写入流程

严格按顺序操作，不得跳步：**验机 → 开启 SSH → 全分区备份 → 写入 U-Boot → 写入固件 → 初始配置**。

### 1. 验机

1. 电脑网线连接路由器 LAN 口，浏览器打开 `192.168.31.1`，完成初始化并设置临时管理密码。
2. 逐个测试 4 个网口与 2.4 GHz、5 GHz 双频 WiFi。
3. 记录原厂固件版本；发现硬件异常时先退换，不得继续写入。

### 2. 开启 SSH

1. 电脑与路由器保持同一网段，电脑使用自动获取地址。
2. 运行 xmir-patcher，按菜单选择开启 SSH，输入路由器管理密码。
3. 执行 `ssh root@192.168.31.1` 验证登录，密码为初始化时设置的管理密码。
4. 原厂固件版本过新导致失败时，先在管理后台降级原厂固件再重试；仍失败则停止操作，不得使用来源不明的解锁工具。

### 3. 全分区备份

SSH 登录路由器后逐分区导出、打包并生成校验文件：

```sh
cat /proc/mtd
mkdir -p /tmp/backup
for p in $(awk -F: '/^mtd[0-9]+:/{print $1}' /proc/mtd); do
  cat /dev/$p > /tmp/backup/$p.bin
done
cat /proc/mtd > /tmp/backup/mtd.txt
cd /tmp && tar czf wr30u-stock-backup.tar.gz backup
sha256sum wr30u-stock-backup.tar.gz > wr30u-stock-backup.sha256
```

检查要求：每个分区文件大小须与 `/proc/mtd` 记录一致且非零；Factory 分区保存本机唯一的 WiFi 校准数据与 MAC 地址，必须确认已备份且大小正确；任一分区缺失或大小不符时重新导出，不得进入下一步。

在电脑上拉回备份，至少保存两份于不同设备，并校验：

```sh
scp root@192.168.31.1:/tmp/wr30u-stock-backup.tar.gz .
scp root@192.168.31.1:/tmp/wr30u-stock-backup.sha256 .
sha256sum -c wr30u-stock-backup.sha256
tar tzf wr30u-stock-backup.tar.gz
```

备份包含本机唯一的校准数据与 MAC 地址，只应保存在本地，不得上传至任何公开位置。

### 4. 写入 U-Boot

1. 按上文对应表从 Releases 下载对应变体的 FIP 文件，并校验 SHA256。
2. 上传至路由器：`scp uboot-yuzhii-*-fip.bin root@192.168.31.1:/tmp/`
3. SSH 登录后以 `/proc/mtd` 确认 FIP 分区名称，再写入：`mtd write /tmp/uboot-yuzhii-*-fip.bin FIP`
4. 写入期间不得断电、不得重启、不得拔网线。
5. 写入完成后断电，按住复位键上电并保持 5–10 秒；电脑网线直连 LAN 口，浏览器打开 `192.168.1.1` 进入救援页面，页面可切换中英文。
6. 无法进入救援页面时，依次更换 LAN 口、关闭电脑代理、重新按复位键上电重试。


### 5. 写入固件

1. 在救援页面选择与固件一致的布局档位（stock 选择 default 档，112m-nmbm 选择 112m 档）。
2. 上传对应的 `sysupgrade.bin` 文件并确认写入。
3. 等待写入完成并自动重启，约 2–5 分钟；期间不得断电或拔网线。
4. 电脑重新获取地址后登录管理页面（默认 `192.168.30.1`，X-Wrt 为 `192.168.15.1`，root 初始密码为空）。
5. 立即设置 root 密码，再配置 WiFi、拨号与订阅。
6. 验证双频 WiFi、4 个网口、联网与硬件加速状态，并重启一次确认配置不丢失。

### 临时启动镜像（initramfs）

每套固件的 Release 除 sysupgrade 主文件外，还附带一个 initramfs 临时启动镜像。两者用途不同，不得混用：

| 文件 | 是否写入闪存 | 重启后 | 用途 |
| --- | --- | --- | --- |
| `sysupgrade.bin` | 是，写入固化 | 保留新系统与配置 | 正式安装、升级 |
| initramfs 镜像 | 否，仅加载到内存运行 | 自动回到原系统，临时改动全部消失 | 刷入前验证、故障救援、对比试用 |

**实现原理：** 在 U-Boot 救援页面上传 initramfs 后，启动程序将其加载到内存中运行，内核与根文件系统均驻留内存，不挂载、不改写闪存中的系统分区与配置区。因此只要不在临时系统中主动执行刷机、写入分区等操作，原系统的固件、配置与数据均不丢失，重启或断电后即恢复原状；临时系统中所做的配置修改与软件安装则不会保存。

**用途：**

- 正式刷入前验证该套固件能否正常启动，以及双频 WiFi、4 个网口、无线驱动与加速功能是否正常，避免刷入后才发现无法使用。
- 在多套固件之间对比试用，无须反复刷写闪存。
- 现有系统损坏时临时进入系统，备份数据或重新刷入 sysupgrade 主文件。

**精简说明：** initramfs 为精简版，不带 Nikki 与 adblock-fast，以减小镜像体积与内存占用；因此它只能验证启动与硬件功能，不能验证代理与去广告效果，完整功能以 sysupgrade 主文件为准。临时系统占用内存运行，256 MB 内存下不适合长期使用或安装大型软件包。

**使用方法：**

1. 下载目标固件对应的 initramfs 镜像与该套的 `sha256sums`，在同一目录执行 `sha256sum -c <校验文件>` 验证完整性。stock 布局为 `initramfs-factory.ubi`，112m-nmbm 布局为 `initramfs-kernel.bin`。
2. 断电后按住复位键上电并保持 5–10 秒，电脑网线直连 LAN 口，浏览器打开 `192.168.1.1` 进入救援页面。
3. 选择与该套固件一致的布局档位（stock 选择 default 档，112m-nmbm 选择 112m 档），上传 initramfs 镜像。机型与布局必须匹配，临时启动不等于无风险，选错镜像可能无法启动，此时重启即可回到原系统。
4. 等待启动完成后登录管理页面（默认 `192.168.30.1`，X-Wrt 为 `192.168.15.1`，root 初始密码为空），验证双频 WiFi、网口与联网状态。
5. 验证通过后，重新进入救援页面上传同套固件的 `sysupgrade.bin` 正式写入；不写入则直接重启，回到原系统。

### 恢复方法

- **固件损坏：** 按住复位键上电进入救援页面，选择正确布局档位，重新上传 sysupgrade 固件；也可先用 initramfs 临时启动镜像进入系统备份数据，方法见上文“临时启动镜像（initramfs）”。
- **恢复原厂系统：** 救援页面选择 stock 档位并上传原厂固件；或使用全分区备份逐分区写回系统分区后重启。
- **恢复原厂 U-Boot：** 在当前系统 SSH 中将备份包内的 FIP 分区文件写回 FIP 分区，重启后恢复原厂启动程序，救援页面同时失效。
- **Factory 分区：** 严禁写入其他机器的备份；仅在本机 Factory 分区确认损坏时，才可写回本机备份。
- **U-Boot 损坏：** 救援页面无法进入时，只能拆机连接串口（TTL）恢复。因此写入 U-Boot 前必须完成备份与文件校验，写入时必须保证供电稳定。

## 初始配置要点

以下事项中，可由构建预置的已写入 `common/preset.sh` 的首次启动脚本，其余须在刷入后自行配置：

- **WAN 的 IPv6 子接口须关闭。** PPPoE 拨号时 `wan_6` 接口会反复 down/setup 死循环，CPU 占用接近满载且全网卡顿。处理方法：`uci set network.wan.ipv6=0` 后重启网络；独立的 `wan6`（DHCPv6、IPv6 前缀委派）不受影响，保留即可。此项已由预置脚本在首次启动时执行。
- **zram 必须随固件构建，不能在线安装。** 内核模块与固件内核的版本校验（vermagic）及结构体大小绑定，在线软件源的 `kmod-*` 包与本机内核不一致时拒绝安装，强制解包亦无法加载。因此 `kmod-zram` 与 `zram-swap` 随固件一同构建（默认开启，预置为内存的 50%、lz4 压缩）。同理，在线软件源只可按需安装单个用户态软件包，不得执行全量升级，不得安装内核模块。
- **Nikki 的内存占用须精简规则。** 256 MB 内存下，完整规则集与 Geo 数据全量载入时可用内存一度降至约 9 MB 并触发 OOM。有效的精简方式：Geo 改为省内存加载模式；国内直连保留核心域名与 IP 规则集，删除与兜底代理规则重复的分类规则；规则提供者使用本地文件，不得指向不存在的本地转换服务地址。精简后可用内存恢复至约 24 MB。手动安装 Nikki 时核心文件体积较大，须先经 UPX 压缩再写入。
- **订阅自动更新须先更新、后重启。** 核心停止期间直连下载订阅会失败并保留旧文件；正确顺序为核心运行中先拉取新订阅，再重启应用。规则集更新应安排在订阅更新之前。
- **adblock-fast 选用轻量列表。** 内存约束下选用小型拦截列表并开启压缩缓存；其强制 DNS 选项须关闭，避免与 Nikki 的 DNS 劫持叠加。被 Nikki 劫持 DNS 的设备由 Nikki 规则去广告，其余设备由 adblock-fast 拦截，两者分工不冲突。
- **DHCP 保留不得重复。** 同一 IP 地址存在两条 MAC 保留时，dnsmasq 会因地址重复崩溃，DHCP 与 DNS 同时失效。更换绑定 MAC 前必须先删除旧保留。手机开启随机 MAC 时地址每次重连都会变化，须在手机上对该 WiFi 关闭随机 MAC 后再绑定。
- **无用自启服务已由预置脚本关闭**（文件共享发现、网络唤醒、动态域名、SMB、UPnP 等在本机无 USB 的条件下无实际用途）。
- **fwx 仪表板“在线APP”链接**在上游中写死指向审计设置页，本仓库在构建时将其修正为定位到仪表板“正在访问”列表（见 `firmwares/fanchmwrt/closed/diy-part2.sh`）。

## 常见问题

**112m 是什么？** 将原厂约 34 MB 内核分区与约 78 MB 系统分区合并为一个 112 MB 分区，不触及校准与启动分区；原厂启动程序无法识别该布局，因此需要多布局 U-Boot。恢复原厂系统即恢复原布局。

**为什么不预装 AdGuard Home、SQM？** AdGuard Home 内存占用约 160 MB，与 Nikki 无法在 256 MB 内存中共存；SQM 与硬件加速冲突。去广告使用 adblock-fast，默认开启。

**在线软件包页面刷新报错？** 软件源索引拉取耗时较长，页面容易超时；先在终端执行一次 `apk update` 再打开页面。内核模块无法在线安装，原因见上文初始配置要点。

## 仓库结构

```
.github/workflows/
  build-wr30u.yml    固件构建：八套映射表在 Load firmware definition 一步，all/定时全编八套
  build-uboot.yml    U-Boot 构建：hanwckf / yuzhii 两套 multi-layout
common/              八套共用：开关定义（lib.sh）、闭源移植（closed-transplant.sh）、
                     首次启动预置（preset.sh）、构建断言（assert.sh）、Release 说明生成
firmwares/           四固件共八套，目录与产物名一一对应（见上表）
  immortalwrt/       25.12-closed / 24.10-closed
  fanchmwrt/         closed / open
  x-wrt/             closed / open
  openwrt/           closed / open
    <版本>/          每版固定四件：source.env（上游源码定义）、config（构建配置）、
                     diy-part1.sh（构建前定制）、diy-part2.sh（构建后定制）
uboot/               U-Boot 本地补丁与上游 issues 修复清单
README.md            本文件：八套对照、写入流程
```

新增一版固件的方法：在 `firmwares/<固件>/` 下新建版本目录并放入上述四件，再在 `build-wr30u.yml` 映射表与全编 matrix 各加一行，最后更新本文件对照表。

## 引用与许可

本仓库仅负责选型、配置与构建编排，版权归各上游作者所有，使用时遵守其许可证。固件源码来自 chasey-dev、padavanonly、FanchmWrt、X-Wrt、OpenWrt、ImmortalWrt；闭源 mt_wifi 来自 MediaTek SDK。U-Boot 源码来自 Yuzhii0718 与 hanwckf。插件与工具包括 Nikki、adblock-fast、xmir-patcher。版本与关键组件见对应 Release 说明；Release 产物为各套主文件（sysupgrade，写入固化）、initramfs 精简临时启动镜像（不带 Nikki 与 adblock-fast，重启后不保留）与一个 sha256sums 校验文件。
