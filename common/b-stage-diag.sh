#!/bin/sh
# WR30U B阶段网络诊断：串口/本地控制台直接运行 wr30u-diag，输出全量采集
echo "== date/uptime =="; date; uptime; uname -a
echo "== dmesg =="; dmesg
echo "== logread =="; logread
echo "== ip link =="; ip link
echo "== ip addr =="; ip addr
echo "== ip route =="; ip route
echo "== bridge link =="; bridge link 2>/dev/null || brctl show
echo "== bridge vlan show =="; bridge vlan show 2>/dev/null
echo "== network.interface dump =="; ubus call network.interface dump 2>/dev/null
echo "== /proc/net/dev =="; cat /proc/net/dev
echo "== /proc/modules =="; cat /proc/modules
echo "== /sys/class/net =="; ls -l /sys/class/net/
echo "== ps w =="; ps w
echo "== checks =="
[ -d /sys/class/net/br-lan ] && echo "br-lan: exists" || echo "br-lan: MISSING"
for i in lan2 lan3 lan4 wan eth0; do
  [ -d "/sys/class/net/$i" ] && echo "$i: exists carrier=$(cat /sys/class/net/$i/carrier 2>/dev/null) master=$(basename $(readlink /sys/class/net/$i/master 2>/dev/null) 2>/dev/null)" || echo "$i: MISSING"
done
ip addr show br-lan 2>/dev/null | grep -E 'inet |state'
pgrep -a dnsmasq || echo "dnsmasq: NOT RUNNING"
pgrep -a netifd || echo "netifd: NOT RUNNING"
grep -E 'mt_wifi|conninfra|hnat|warp|wed|eth|switch|dsa' /proc/modules || echo "no mt_wifi/conninfra/hnat/warp in /proc/modules"
ls /lib/modules/*/ 2>/dev/null | grep -E 'mt_wifi|conninfra|hnat|warp'
uci show network 2>/dev/null; uci show dhcp 2>/dev/null; uci show turboacc 2>/dev/null || echo "turboacc config: absent"
