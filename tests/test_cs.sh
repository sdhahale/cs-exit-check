#!/usr/bin/env bash
# cs 单元测试：bash tests/test_cs.sh
cd "$(dirname "$0")/.." || exit 1

CS_SOURCED=1
# shellcheck source=../cs.sh
. ./cs.sh
USE_COLOR=0
setup_color

PASS=0
FAIL=0
eq() { # 描述 实际 期望
    if [ "$2" = "$3" ]; then
        PASS=$((PASS + 1))
    else
        FAIL=$((FAIL + 1))
        printf 'FAIL: %s\n  实际: [%s]\n  期望: [%s]\n' "$1" "$2" "$3"
    fi
}
ok()  { if eval "$2"; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); printf 'FAIL: %s\n' "$1"; fi; }
nok() { if eval "$2"; then FAIL=$((FAIL + 1)); printf 'FAIL: %s\n' "$1"; else PASS=$((PASS + 1)); fi; }

echo "== 域名清洗 =="
eq "纯域名"       "$(clean_domain 'example.com')" "example.com"
eq "大写"         "$(clean_domain 'WWW.Example.COM')" "www.example.com"
eq "完整网址"     "$(clean_domain 'https://www.example.com/path/a?b=1#x')" "www.example.com"
eq "带端口"       "$(clean_domain 'http://example.com:8443/x')" "example.com"
eq "首尾空白"     "$(clean_domain '   chatgpt.com  ')" "chatgpt.com"
eq "末尾点"       "$(clean_domain 'example.com.')" "example.com"
eq "带用户信息"   "$(clean_domain 'https://user:pw@example.com/')" "example.com"
eq "仅问号参数"   "$(clean_domain 'example.com?x=1')" "example.com"
eq "IPv6 带端口"  "$(clean_domain 'https://[2606:4700::1]:443/')" "2606:4700::1"
eq "IPv4"         "$(clean_domain '1.1.1.1')" "1.1.1.1"

echo "== 目标校验 =="
ok  "合法域名"      'valid_target example.com'
ok  "多级域名"      'valid_target a.b-c.example.co.uk'
ok  "IP 地址"       'valid_target 8.8.8.8'
ok  "IPv6 地址"     'valid_target 2001:db8::1'
nok "无点"          'valid_target localhost'
nok "连续点"        'valid_target a..com'
nok "连字符开头"    'valid_target -a.com'
nok "含空格"        'valid_target "ex ample.com"'
nok "空字符串"      'valid_target ""'

echo "== IP 判断 =="
ok  "ip4"           'is_ip4 1.2.3.4'
nok "ip4 非法"      'is_ip4 1.2.3'
ok  "ip6"           'is_ip6 2606:4700:4700::1111'
nok "ip6 非法"      'is_ip6 example.com'
ok  "私网 10"       'is_private 10.0.0.1'
ok  "私网 172.16"   'is_private 172.16.0.2'
ok  "私网 172.31"   'is_private 172.31.255.1'
nok "公网 172.32"   'is_private 172.32.0.1'
ok  "CGNAT"         'is_private 100.64.1.1'
nok "公网 100.128"  'is_private 100.128.0.1'
ok  "ULA v6"        'is_private fd00::1'
nok "公网 v6"       'is_private 2606:4700::1'
ok  "FakeIP"        'is_fakeip 198.18.0.5'
nok "非 FakeIP"     'is_fakeip 104.18.32.47'

echo "== JSON 解析 =="
J1='{
  "ip": "1.1.1.1",
  "city": "Los Angeles",
  "country": "US",
  "org": "AS13335 Cloudflare, Inc."
}'
eq "ipinfo country" "$(json_get "$J1" country)" "US"
eq "ipinfo city"    "$(json_get "$J1" city)" "Los Angeles"
eq "ipinfo org"     "$(json_get "$J1" org)" "AS13335 Cloudflare, Inc."
J2='{"status":"success","countryCode":"JP","city":"Tokyo","as":"AS2516 KDDI CORPORATION"}'
eq "ip-api countryCode" "$(json_get "$J2" countryCode)" "JP"
eq "ip-api as"          "$(json_get "$J2" as)" "AS2516 KDDI CORPORATION"
J3='{"asn":13335,"country_code":"US","asn_organization":"Cloudflare"}'
eq "ip.sb 数字字段"     "$(json_get "$J3" asn)" "13335"
eq "缺失字段"           "$(json_get "$J3" city)" ""
eq "asn_of"             "$(asn_of 'AS906 DMIT Cloud')" "AS906"

echo "== DoH / Trace / 路由解析 =="
D1='{"Status":0,"Question":[{"name":"chatgpt.com","type":1}],"Answer":[{"name":"chatgpt.com","type":5,"TTL":60,"data":"x.cdn.com."},{"name":"x.cdn.com","type":1,"TTL":60,"data":"104.18.32.47"}]}'
eq "DoH A 记录(跳过 CNAME)" "$(doh_parse "$D1" 1)" "104.18.32.47"
D2='{"Status":0,"Answer":[{"name":"a.com.","TTL":300,"type":28,"data":"2606:4700::6812:2f"}]}'
eq "DoH AAAA(字段乱序)"     "$(doh_parse "$D2" 28)" "2606:4700::6812:2f"
eq "DoH 无结果"             "$(doh_parse '{"Status":3}' 1)" ""
T1=$'fl=29f12\nh=chatgpt.com\nip=104.28.212.10\nts=1.2\ncolo=NRT\nloc=JP\nwarp=on\n'
eq "trace ip"   "$(trace_field "$T1" ip)" "104.28.212.10"
eq "trace loc"  "$(trace_field "$T1" loc)" "JP"
eq "trace warp" "$(trace_field "$T1" warp)" "on"
RT='104.18.32.47 via 10.0.0.1 dev eth0 src 10.0.0.2 uid 0'
eq "route dev" "$(kv_after "$RT" dev)" "eth0"
eq "route src" "$(kv_after "$RT" src)" "10.0.0.2"
RT6='2606:4700::1 from :: dev warp proto kernel src 2606:4700:110:8a::1 metric 1024 pref medium'
eq "route6 dev" "$(kv_after "$RT6" dev)" "warp"
eq "pick_ip 4" "$(printf 'x.cdn.com.\n1.2.3.4\n' | pick_ip 4)" "1.2.3.4"
eq "pick_ip 6 过滤映射地址" "$(printf '::ffff:1.2.3.4\n2001:db8::1\n' | pick_ip 6)" "2001:db8::1"

echo "== CF 响应头 / 批量 GeoIP 解析 / 快速 DNS 判定 =="
ok  "CF-Ray 响应头"       'is_cf_hdr "$(printf "HTTP/2 200\r\ncf-ray: 8abc-NRT\r\n")"'
ok  "Server Cloudflare"   'is_cf_hdr "$(printf "HTTP/2 403\r\nServer: cloudflare\r\n")"'
nok "非 CF 响应头"        'is_cf_hdr "$(printf "HTTP/2 200\r\nserver: gws\r\n")"'
eq  "clean_org 去后缀"    "$(clean_org 'AS13335 Cloudflare, Inc.')" "AS13335 Cloudflare"
B1='[{"status":"success","countryCode":"US","city":"Los Angeles","isp":"Cloudflare","as":"AS13335 Cloudflare, Inc.","query":"1.1.1.1"},{"status":"fail","query":"10.0.0.1"},{"status":"success","countryCode":"JP","city":"Tokyo","isp":"KDDI","as":"AS2516 KDDI","query":"8.8.4.4"}]'
BR=$(geo_batch_parse "$B1")
eq  "批量 GeoIP 条数"     "$(printf '%s\n' "$BR" | grep -c '|')" "2"
eq  "批量 GeoIP 第一条"   "$(printf '%s\n' "$BR" | head -n1)" "1.1.1.1|US|Los Angeles|AS13335 Cloudflare"
eq  "批量 GeoIP 第二条"   "$(printf '%s\n' "$BR" | tail -n1)" "8.8.4.4|JP|Tokyo|AS2516 KDDI"
eq  "快速 DNS FakeIP"     "$(detect_dns_fast example.com 198.18.0.1 93.184.216.34)" "fakeip"
eq  "快速 DNS 相同"       "$(detect_dns_fast example.com 1.2.3.4 1.2.3.4)" ""
eq  "快速 DNS 同/24"      "$(detect_dns_fast example.com 1.2.3.4 1.2.3.99)" ""
eq  "快速 DNS 需查Geo"    "$(detect_dns_fast example.com 1.2.3.4 5.6.7.8)" "need_geo"

echo "== 显示宽度 =="
strw "abc";        eq "ASCII 宽度" "$_W" "3"
strw "中文";       eq "中文宽度"   "$_W" "4"
strw "Trace直测";  eq "混合宽度"   "$_W" "9"
eq "pad 填充" "$(pad "路由" 6)|" "路由  |"

echo "== 站点库 =="
load_sites
CNT=$(printf '%s\n' "$SITES" | grep -c '|')
ok "内置站点 >= 60 个 (当前 $CNT)" '[ "$CNT" -ge 60 ]'
BAD=$(printf '%s\n' "$SITES" | awk -F'|' 'NF!=3' | wc -l | tr -d ' ')
eq "每行 3 个字段" "$BAD" "0"
for d in $(printf '%s\n' "$SITES" | cut -d'|' -f3); do
    valid_target "$d" || { FAIL=$((FAIL + 1)); echo "FAIL: 非法站点域名 $d"; }
done
for c in stream ai social bank tech game cn; do
    ok "分类 $c 存在" "cat_list | grep -qx $c"
done
DUP=$(printf '%s\n' "$SITES" | cut -d'|' -f1,3 | sort | uniq -d)
eq "同分类无重复域名" "$DUP" ""

TMPC=$(mktemp)
printf '# 注释\n\nmysite|My Blog|blog.example.com\nmysite|api.example.com\n  ai | Kimi | kimi.moonshot.cn \n' > "$TMPC"
SITES_CONF="$TMPC" load_sites
ok "自定义分类加载" "printf '%s\n' \"\$SITES\" | grep -qx 'mysite|My Blog|blog.example.com'"
ok "两字段简写"     "printf '%s\n' \"\$SITES\" | grep -qx 'mysite|api.example.com|api.example.com'"
ok "去除空白"       "printf '%s\n' \"\$SITES\" | grep -qx 'ai|Kimi|kimi.moonshot.cn'"
ok "自定义分类出现在列表" "cat_list | grep -qx mysite"
rm -f "$TMPC"

echo "== 参数解析 =="
DOMAINS=(); IP_MODE=""; CATS=""; JOBS=16; PROXY=""; ACTION=""
parse_args -4 -c ai,stream -j 10 -x socks5h://127.0.0.1:1080 a.com b.com
eq "-4"      "$IP_MODE" "4"
eq "-c"      "$CATS" "ai,stream"
eq "-j"      "$JOBS" "10"
eq "-x"      "$PROXY" "socks5h://127.0.0.1:1080"
eq "域名个数" "${#DOMAINS[@]}" "2"
ACTION=""; parse_args --update; eq "--update" "$ACTION" "update"
CATS="";   parse_args -a;       eq "-a" "$CATS" "all"
eq "非法 -j 退出" "$( (parse_args -j abc) >/dev/null 2>&1; echo $?)" "1"
eq "未知选项退出" "$( (parse_args --bad) >/dev/null 2>&1; echo $?)" "1"

echo
echo "通过: $PASS  失败: $FAIL"
[ "$FAIL" -eq 0 ]
