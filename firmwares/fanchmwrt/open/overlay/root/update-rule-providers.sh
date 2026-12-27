#!/bin/sh
# Update Nikki rule provider files from ACL4SSR lists (jsdelivr first, raw fallback)
DIR=/etc/nikki/run/providers
mkdir -p "$DIR"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
fail=0
fetch() { # $1 src $2 out
  jsd=$(echo "$1" | sed -E 's#https://raw.githubusercontent.com/([^/]+)/([^/]+)/(refs/heads/)?([^/]+)/#https://cdn.jsdelivr.net/gh/\1/\2@\4/#')
  curl -fsSL -m 25 "$jsd" -o "$2" 2>/dev/null && [ -s "$2" ] && return 0
  curl -fsSL -m 25 "$1" -o "$2" 2>/dev/null && [ -s "$2" ] && return 0
  return 1
}
convert() { # $1 list $2 behavior $3 out
  echo "payload:" > "$3.tmp"
  if [ "$2" = domain ]; then
    tr -d '\r' < "$1" | sed -n "s/^DOMAIN-SUFFIX,\([^,]*\).*/  - '+.\1'/p; s/^DOMAIN-WILDCARD,\([^,]*\).*/  - '\1'/p; s/^DOMAIN,\([^,]*\).*/  - '\1'/p" >> "$3.tmp"
  else
    tr -d '\r' < "$1" | sed -n "s/^IP-CIDR6,\([^,]*\).*/  - '\1'/p; s/^IP-CIDR,\([^,]*\).*/  - '\1'/p" >> "$3.tmp"
  fi
  n=$(grep -c "^  -" "$3.tmp")
  if [ "$n" -gt 0 ]; then mv "$3.tmp" "$3"; echo "ok $3 $n"; else rm -f "$3.tmp"; echo "empty $3"; return 1; fi
}
fetch "https://raw.githubusercontent.com/cmliu/ACL4SSR/refs/heads/main/Clash/PlayStore.list" "$TMP/f0.list" || fail=1
[ -s "$TMP/f0.list" ] && convert "$TMP/f0.list" domain "$DIR/10921647374087411861_domain.yaml" || fail=1
fetch "https://raw.githubusercontent.com/ACL4SSR/ACL4SSR/master/Clash/LocalAreaNetwork.list" "$TMP/f1.list" || fail=1
[ -s "$TMP/f1.list" ] && convert "$TMP/f1.list" domain "$DIR/7156953299935574564_domain.yaml" || fail=1
[ -s "$TMP/f1.list" ] && convert "$TMP/f1.list" ipcidr "$DIR/7156953299935574564_ipcidr.yaml" || fail=1
fetch "https://raw.githubusercontent.com/ACL4SSR/ACL4SSR/master/Clash/UnBan.list" "$TMP/f2.list" || fail=1
[ -s "$TMP/f2.list" ] && convert "$TMP/f2.list" domain "$DIR/7573362162235439048_domain.yaml" || fail=1
fetch "https://raw.githubusercontent.com/ACL4SSR/ACL4SSR/master/Clash/BanAD.list" "$TMP/f3.list" || fail=1
[ -s "$TMP/f3.list" ] && convert "$TMP/f3.list" domain "$DIR/5345470858595246832_domain.yaml" || fail=1
fetch "https://raw.githubusercontent.com/ACL4SSR/ACL4SSR/master/Clash/BanProgramAD.list" "$TMP/f4.list" || fail=1
[ -s "$TMP/f4.list" ] && convert "$TMP/f4.list" domain "$DIR/12627286518854712958_domain.yaml" || fail=1
[ -s "$TMP/f4.list" ] && convert "$TMP/f4.list" ipcidr "$DIR/12627286518854712958_ipcidr.yaml" || fail=1
fetch "https://raw.githubusercontent.com/cmliu/ACL4SSR/main/Clash/adobe.list" "$TMP/f5.list" || fail=1
[ -s "$TMP/f5.list" ] && convert "$TMP/f5.list" domain "$DIR/10980425190736881570_domain.yaml" || fail=1
fetch "https://raw.githubusercontent.com/ACL4SSR/ACL4SSR/master/Clash/GoogleCN.list" "$TMP/f6.list" || fail=1
[ -s "$TMP/f6.list" ] && convert "$TMP/f6.list" domain "$DIR/18094093153187793194_domain.yaml" || fail=1
fetch "https://raw.githubusercontent.com/ACL4SSR/ACL4SSR/master/Clash/Ruleset/SteamCN.list" "$TMP/f7.list" || fail=1
[ -s "$TMP/f7.list" ] && convert "$TMP/f7.list" domain "$DIR/9218514496462299588_domain.yaml" || fail=1
fetch "https://raw.githubusercontent.com/ACL4SSR/ACL4SSR/master/Clash/Telegram.list" "$TMP/f8.list" || fail=1
[ -s "$TMP/f8.list" ] && convert "$TMP/f8.list" domain "$DIR/6502624741183612233_domain.yaml" || fail=1
[ -s "$TMP/f8.list" ] && convert "$TMP/f8.list" ipcidr "$DIR/6502624741183612233_ipcidr.yaml" || fail=1
fetch "https://raw.githubusercontent.com/ACL4SSR/ACL4SSR/master/Clash/ProxyMedia.list" "$TMP/f9.list" || fail=1
[ -s "$TMP/f9.list" ] && convert "$TMP/f9.list" domain "$DIR/11865208451954205364_domain.yaml" || fail=1
[ -s "$TMP/f9.list" ] && convert "$TMP/f9.list" ipcidr "$DIR/11865208451954205364_ipcidr.yaml" || fail=1
fetch "https://raw.githubusercontent.com/ACL4SSR/ACL4SSR/master/Clash/ProxyLite.list" "$TMP/f10.list" || fail=1
[ -s "$TMP/f10.list" ] && convert "$TMP/f10.list" domain "$DIR/2797519971897865672_domain.yaml" || fail=1
[ -s "$TMP/f10.list" ] && convert "$TMP/f10.list" ipcidr "$DIR/2797519971897865672_ipcidr.yaml" || fail=1
fetch "https://raw.githubusercontent.com/ACL4SSR/ACL4SSR/master/Clash/ChinaDomain.list" "$TMP/f11.list" || fail=1
[ -s "$TMP/f11.list" ] && convert "$TMP/f11.list" domain "$DIR/4162648423616508953_domain.yaml" || fail=1
[ -s "$TMP/f11.list" ] && convert "$TMP/f11.list" ipcidr "$DIR/4162648423616508953_ipcidr.yaml" || fail=1
fetch "https://raw.githubusercontent.com/ACL4SSR/ACL4SSR/master/Clash/ChinaCompanyIp.list" "$TMP/f12.list" || fail=1
[ -s "$TMP/f12.list" ] && convert "$TMP/f12.list" ipcidr "$DIR/2560834305431378741_ipcidr.yaml" || fail=1
fetch "https://raw.githubusercontent.com/cmliu/ACL4SSR/main/Clash/CloudflareCIDR.list" "$TMP/f13.list" || fail=1
[ -s "$TMP/f13.list" ] && convert "$TMP/f13.list" ipcidr "$DIR/14352722924697729642_ipcidr.yaml" || fail=1
exit $fail
