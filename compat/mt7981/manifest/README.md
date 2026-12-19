# MT7981B 闭源兼容层清单（R1）
- 黄金基线: chasey-dev/immortalwrt-mt798x-rebase 6b6cb49719cc3ec228ee373fe767ddf48c525a70, kernel 6.12.118
- 必需: mt_wifi conninfra mediatek_hnat warp wifi-dats switch mii_mgr regs datconf ucode-mod-datconf ucode-mod-l1parser iwinfo-ucode mtwifi-cfg-ucode luci-app-mtwifi-cfg
- 额外加速默认关: turboacc shortcut-fe natflow fwx flow_offloading/flow_offloading_hw=0
- 内核层同源整体移植，不拆单patch，不复制.ko
