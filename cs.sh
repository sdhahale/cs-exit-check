#!/usr/bin/env bash
#
#  cs - VPS 真实出口分流检测工具
#  一键测出 VPS 访问任意网站时实际命中的分流方式与真实出口 IP
#
#  项目地址: https://github.com/sdhahale/cs-exit-check
#  License : MIT
#
#  CS_EXIT_CHECK_MARKER  (安装/更新校验标记，请勿删除)
#

VERSION="1.1.0"
REPO="${CS_REPO:-sdhahale/cs-exit-check}"
BRANCH="${CS_BRANCH:-main}"
CS_MIRROR="${CS_MIRROR:-}"
RAW_URL="${CS_MIRROR}https://raw.githubusercontent.com/${REPO}/${BRANCH}"

# ---------------------------- 默认参数 ----------------------------
TIMEOUT=4          # 单个请求最大耗时(秒)
JOBS=16            # 批量测试并发数
IP_MODE=""         # 空=系统默认 | 4 | 6
PROXY=""           # 代理地址
CATS=""            # 要测试的分类
ACTION=""          # help|version|list|update|uninstall
DOMAINS=()
USE_COLOR=1
CONF_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/cs"
SITES_CONF="${CS_SITES_CONF:-$CONF_DIR/sites.conf}"
GEO_CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/cs"
UA="Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
WORK=""

DEF4=""; DEF6=""; DEFDEV4=""; DEFDEV6=""; DEFSRC4=""; DEFSRC6=""; PROXY_EXIT=""; HAS_IP_CMD=0

RE_IP4='^([0-9]{1,3}\.){3}[0-9]{1,3}$'
RE_IP6='^[0-9A-Fa-f:.]*:[0-9A-Fa-f:.]*$'
RE_DOMAIN='^([a-z0-9_]([a-z0-9_-]{0,61}[a-z0-9])?\.)+[a-z][a-z0-9-]{0,62}$'

# 大型 CDN / 品牌自有网络关键词：本机 DNS 与公共 DNS 解析到这些网络时视为正常 CDN 调度，不判定为 DNS 解锁
CDN_RE='akamai technologies|akamai international|cloudflare|amazon|aws|google llc|google$|fastly|microsoft|edgecast|edgio|verizon|limelight|alibaba|aliyun|tencent|cdn77|datacamp|apple|facebook|meta platforms|netflix|twitter|x corp|telegram|bytedance|tiktok|baidu|stackpath|highwinds|level 3|lumen|centurylink|bunny|g-core|gcore|imperva|incapsula|sucuri|discord|spotify|wikimedia|github|valve|sony|disney|bamtech|hulu|warner|wangsu|chinanetcenter|chinacache|kingsoft|huawei|netease|qiniu|ucloud|oracle|salesforce|vercel|byteplus|volcengine|paypal|ebay|twitch|reddit|linkedin|yahoo|bilibili|china telecom|chinanet|china unicom|china mobile|cernet|internap|tata communications|ntt'

# ---------------------------- 内置站点库 ----------------------------
# 格式: 分类|显示名|域名
builtin_sites() {
cat <<'EOF'
stream|Netflix|www.netflix.com
stream|YouTube|www.youtube.com
stream|Disney+|www.disneyplus.com
stream|HBO Max|www.hbomax.com
stream|Prime Video|www.primevideo.com
stream|Hulu|www.hulu.com
stream|Spotify|open.spotify.com
stream|TikTok|www.tiktok.com
stream|Twitch|www.twitch.tv
stream|DAZN|www.dazn.com
stream|Paramount+|www.paramountplus.com
stream|Abema|abema.tv
stream|Bilibili Intl|www.bilibili.tv
stream|iQIYI Intl|www.iq.com
ai|ChatGPT|chatgpt.com
ai|OpenAI API|api.openai.com
ai|Claude|claude.ai
ai|Claude API|api.anthropic.com
ai|Gemini|gemini.google.com
ai|Copilot|copilot.microsoft.com
ai|Perplexity|www.perplexity.ai
ai|Grok|grok.com
ai|Midjourney|www.midjourney.com
ai|Poe|poe.com
ai|Hugging Face|huggingface.co
ai|Cursor|cursor.com
social|Facebook|www.facebook.com
social|Instagram|www.instagram.com
social|X (Twitter)|x.com
social|Telegram|web.telegram.org
social|WhatsApp|web.whatsapp.com
social|Discord|discord.com
social|Reddit|www.reddit.com
social|LinkedIn|www.linkedin.com
social|Threads|www.threads.com
bank|PayPal|www.paypal.com
bank|Wise|wise.com
bank|Stripe|stripe.com
bank|Revolut|www.revolut.com
bank|Chase|www.chase.com
bank|Bank of America|www.bankofamerica.com
bank|Citi|www.citi.com
bank|HSBC|www.hsbc.com
bank|Wells Fargo|www.wellsfargo.com
bank|Visa|www.visa.com
bank|Mastercard|www.mastercard.com
tech|Microsoft|www.microsoft.com
tech|MS Login|login.microsoftonline.com
tech|Outlook|outlook.live.com
tech|Xbox|www.xbox.com
tech|Apple|www.apple.com
tech|iCloud|www.icloud.com
tech|App Store|apps.apple.com
tech|Google|www.google.com
tech|Google Play|play.google.com
tech|GitHub|github.com
game|Steam|store.steampowered.com
game|Epic Games|store.epicgames.com
game|PlayStation|www.playstation.com
game|Amazon|www.amazon.com
game|eBay|www.ebay.com
cn|Baidu|www.baidu.com
cn|Taobao|www.taobao.com
cn|QQ|www.qq.com
cn|Bilibili|www.bilibili.com
cn|NetEase|www.163.com
EOF
}

cat_title() {
    case "$1" in
        stream) echo "流媒体" ;;
        ai)     echo "AI" ;;
        social) echo "社交" ;;
        bank)   echo "银行支付" ;;
        tech)   echo "微软/苹果/谷歌" ;;
        game)   echo "游戏/购物" ;;
        cn)     echo "国内常用" ;;
        custom) echo "自定义" ;;
        *)      echo "$1" ;;
    esac
}

# ---------------------------- 基础工具 ----------------------------
setup_color() {
    if [ "$USE_COLOR" = 1 ] && [ -t 1 ] && [ -z "${NO_COLOR:-}" ] && [ "${TERM:-}" != "dumb" ]; then
        R=$'\033[31m'; G=$'\033[32m'; Y=$'\033[33m'; B=$'\033[34m'; M=$'\033[35m'
        C=$'\033[36m'; W=$'\033[1m'; D=$'\033[2m'; N=$'\033[0m'
    else
        R=""; G=""; Y=""; B=""; M=""; C=""; W=""; D=""; N=""
    fi
}

info() { printf '%s\n' "${C}[信息]${N} $*"; }
warn() { printf '%s\n' "${Y}[警告]${N} $*" >&2; }
err()  { printf '%s\n' "${R}[错误]${N} $*" >&2; }
die()  { err "$*"; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }
nap()  { sleep 0.1 2>/dev/null || sleep 1; }
line() { printf '%s\n' "${D}------------------------------------------------------------------------------${N}"; }
dline() { printf '%s\n' "${B}==============================================================================${N}"; }

is_ip4() { [[ $1 =~ $RE_IP4 ]]; }
is_ip6() { [[ $1 =~ $RE_IP6 ]]; }
is_ip()  { is_ip4 "$1" || is_ip6 "$1"; }

# 内网 / 保留地址
is_private() {
    case "$1" in
        10.*|127.*|0.*|169.254.*|192.168.*|172.1[6-9].*|172.2[0-9].*|172.3[0-1].*) return 0 ;;
        100.6[4-9].*|100.[7-9][0-9].*|100.1[0-1][0-9].*|100.12[0-7].*) return 0 ;;
        198.18.*|198.19.*) return 0 ;;
        ::1|[fF][eE]80:*|[fF][cCdD]*) return 0 ;;
    esac
    return 1
}

# Clash / sing-box / Surge 等 FakeIP 地址段
is_fakeip() {
    case "$1" in
        198.18.*|198.19.*|[fF][cC]00:*|[fF][dD][fF][eE]:[dD][cC][bB][aA]:*) return 0 ;;
    esac
    return 1
}

# 计算终端显示宽度（中文占 2 格，与系统 locale 无关）
strw() {
    local s="$1" t
    local LC_ALL=C
    t="${s//[ -~]/}"
    _W=$(( ${#s} - ${#t} + (${#t} / 3) * 2 ))
}

# 左对齐填充到指定显示宽度
pad() {
    local s="$1" w="$2"
    strw "$s"
    printf '%s' "$s"
    if [ "$_W" -lt "$w" ]; then printf "%$((w - _W))s" ""; fi
}

# 清洗用户输入：去协议/路径/端口/空白，转小写
clean_domain() {
    local d="$1"
    d="${d#"${d%%[![:space:]]*}"}"
    d="${d%"${d##*[![:space:]]}"}"
    d="${d#*://}"
    d="${d%%/*}"; d="${d%%\?*}"; d="${d%%#*}"; d="${d##*@}"
    case "$d" in
        \[*\]*) d="${d#\[}"; d="${d%%\]*}" ;;
        *:*:*)  ;;
        *:*)    d="${d%%:*}" ;;
    esac
    d=$(printf '%s' "$d" | tr '[:upper:]' '[:lower:]')
    d="${d%.}"
    printf '%s' "$d"
}

valid_target() { [[ $1 =~ $RE_DOMAIN ]] || is_ip "$1"; }

# 轻量 JSON 字段提取（无需 jq）: json_get '<json>' key
json_get() {
    local j k v
    j=$(printf '%s' "$1" | tr -d '\r\n')
    k="$2"
    v=$(printf '%s' "$j" | sed -n "s/.*\"$k\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p")
    if [ -z "$v" ]; then
        v=$(printf '%s' "$j" | sed -n "s/.*\"$k\"[[:space:]]*:[[:space:]]*\([^,}\"[:space:]]*\).*/\1/p")
    fi
    printf '%s' "$v"
}

# 解析 DoH JSON 响应，输出第一个指定类型的记录: doh_parse '<json>' 1|28
doh_parse() {
    printf '%s' "$1" | tr -d '\r\n' | tr '{' '\n' \
        | grep -E "\"type\"[[:space:]]*:[[:space:]]*$2[[:space:]]*[,}]" \
        | sed -n 's/.*"data"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n1
}

# 解析 Cloudflare trace 文本中的字段: trace_field '<text>' key
trace_field() {
    printf '%s\n' "$1" | tr -d '\r' | sed -n "s/^$2=//p" | head -n1
}

# 判断 HTTP 响应头是否属于 Cloudflare
is_cf_hdr() {
    printf '%s\n' "$1" | tr -d '\r' | grep -Eiq '^(cf-ray:|server:[[:space:]]*cloudflare)'
}

# 从 "ip route get" 输出中取关键字后的值: kv_after '<text>' dev
kv_after() {
    printf '%s\n' "$1" | awk -v k="$2" '{for(i=1;i<NF;i++) if($i==k){print $(i+1); exit}}'
}

# 从多行输入中挑出第一个合法 IP: pick_ip 4|6
pick_ip() {
    local l
    while read -r l; do
        if [ "$1" = 6 ]; then
            is_ip6 "$l" && case "$l" in ::ffff:*) ;; *) echo "$l"; return 0 ;; esac
        else
            is_ip4 "$l" && { echo "$l"; return 0; }
        fi
    done
    return 1
}

asn_of() { printf '%s' "$1" | grep -Eo '^AS[0-9]+' | head -n1; }

# 清理运营商名称后缀
clean_org() {
    local o="$1"
    o="${o%, Inc.}"; o="${o%, LLC}"; o="${o% Inc.}"; o="${o% LLC}"
    printf '%s' "$o"
}

# ---------------------------- 网络层 ----------------------------
build_curl() {
    local ct=3
    [ "$TIMEOUT" -lt 3 ] 2>/dev/null && ct="$TIMEOUT"
    CURL_OPTS=(-s -g --connect-timeout "$ct" --max-time "$TIMEOUT" -A "$UA")
    if [ -n "$PROXY" ]; then CURL_OPTS+=(-x "$PROXY"); fi
}
ccurl() { curl "${CURL_OPTS[@]}" "$@" 2>/dev/null; }
lcurl() { ccurl -L --max-redirs 2 "$@"; }

# 获取指定协议栈的公网出口 IP: get_ip 4|6 [额外 curl 参数...]
get_ip() {
    local fam="$1"; shift
    local u out ip urls
    if [ "$fam" = 6 ]; then
        urls=("https://api6.ipify.org" "https://ipv6.icanhazip.com" "https://[2606:4700:4700::1111]/cdn-cgi/trace")
    else
        urls=("https://api.ipify.org" "https://ipv4.icanhazip.com" "https://1.1.1.1/cdn-cgi/trace")
    fi
    for u in "${urls[@]}"; do
        out=$(ccurl "-$fam" "$@" --connect-timeout 2 --max-time 3 "$u")
        case "$out" in
            *ip=*) ip=$(trace_field "$out" ip) ;;
            *)     ip="$out" ;;
        esac
        ip=$(printf '%s' "$ip" | tr -d ' \r\n\t')
        if [ "$fam" = 6 ]; then is_ip6 "$ip" && { echo "$ip"; return 0; }
        else is_ip4 "$ip" && { echo "$ip"; return 0; }; fi
    done
    return 1
}

# 代理模式：获取代理通道的出口 IP（不区分协议栈）
get_ip_any() {
    local u out ip
    for u in "https://api64.ipify.org" "https://1.1.1.1/cdn-cgi/trace" "https://icanhazip.com"; do
        out=$(ccurl --connect-timeout 3 --max-time 5 "$u")
        case "$out" in *ip=*) ip=$(trace_field "$out" ip) ;; *) ip="$out" ;; esac
        ip=$(printf '%s' "$ip" | tr -d ' \r\n\t')
        is_ip "$ip" && { echo "$ip"; return 0; }
    done
    return 1
}

# 本机系统 DNS 解析（逐级回退）: dns_local domain 4|6
dns_local() {
    local d="$1" f="$2" r="" t=A
    [ "$f" = 6 ] && t=AAAA
    if is_ip "$d"; then echo "$d"; return 0; fi
    if have getent; then
        if [ "$f" = 6 ]; then r=$(getent ahostsv6 "$d" 2>/dev/null | awk '{print $1}' | pick_ip 6)
        else r=$(getent ahostsv4 "$d" 2>/dev/null | awk '{print $1}' | pick_ip 4); fi
    fi
    if [ -z "$r" ] && have dig; then
        r=$(dig +short +time=2 +tries=1 "$t" "$d" 2>/dev/null | pick_ip "$f")
    fi
    if [ -z "$r" ] && have host; then
        r=$(host -W 2 -t "$t" "$d" 2>/dev/null | awk '{print $NF}' | pick_ip "$f")
    fi
    if [ -z "$r" ] && have nslookup; then
        r=$(nslookup -type="$t" "$d" 2>/dev/null | awk '/^Name:/{f=1;next} f && /^Address/{for(i=2;i<=NF;i++) print $i}' | pick_ip "$f")
    fi
    printf '%s' "$r"
}

# 公共 DoH 解析（直连 IP，避免被本机 DNS 劫持）: dns_doh domain 4|6
dns_doh() {
    local d="$1" t=1 u j r
    [ "$2" = 6 ] && t=28
    for u in "https://1.1.1.1/dns-query?name=$d&type=$t" \
             "https://8.8.8.8/resolve?name=$d&type=$t" \
             "https://223.5.5.5/resolve?name=$d&type=$t"; do
        j=$(ccurl --connect-timeout 2 --max-time 3 -H 'accept: application/dns-json' "$u")
        r=$(doh_parse "$j" "$t")
        if is_ip "$r"; then echo "$r"; return 0; fi
    done
    return 1
}

# 内核路由查询: route_get ip -> 设置 RT_DEV / RT_SRC
route_get() {
    RT_DEV=""; RT_SRC=""
    [ "$HAS_IP_CMD" = 1 ] || return 1
    local o
    if is_ip6 "$1"; then o=$(ip -6 route get "$1" 2>/dev/null); else o=$(ip route get "$1" 2>/dev/null); fi
    [ -z "$o" ] && return 1
    RT_DEV=$(kv_after "$o" dev)
    RT_SRC=$(kv_after "$o" src)
    [ -n "$RT_DEV" ]
}

# 原子写入缓存文件（并发安全）: cache_write file content
cache_write() {
    local tmpf="$1.$$.$RANDOM"
    printf '%s' "$2" > "$tmpf" 2>/dev/null && mv -f "$tmpf" "$1" 2>/dev/null
    rm -f "$tmpf" 2>/dev/null
    return 0
}

# 绑定指定网卡/源地址查询出口 IP（带缓存）: exit_by_dev dev src 4|6
exit_by_dev() {
    local dev="$1" src="$2" fam="$3" f ip=""
    f="$WORK/dev_${dev}_${fam}"
    if [ -s "$f" ]; then cat "$f"; return 0; fi
    ip=$(get_ip "$fam" --interface "$dev")
    if [ -z "$ip" ] && [ -n "$src" ]; then ip=$(get_ip "$fam" --interface "$src"); fi
    if [ -n "$ip" ]; then cache_write "$f" "$ip"; fi
    printf '%s' "$ip"
}

geo_cache_file() {
    printf '%s/geo_%s' "$GEO_CACHE" "$(printf '%s' "$1" | tr ':.' '__')"
}

# IP 归属地查询（多源回退 + 缓存）: ip_geo ip -> "国家代码|城市|ASN 运营商"
ip_geo() {
    local ip="$1" f j cc="" city="" org="" asn tok=""
    [ -z "$ip" ] && return 0
    if is_private "$ip"; then echo "LAN||内网/保留地址"; return 0; fi
    f=$(geo_cache_file "$ip")
    if [ -s "$f" ]; then cat "$f"; return 0; fi
    [ -n "${IPINFO_TOKEN:-}" ] && tok="?token=$IPINFO_TOKEN"
    j=$(ccurl --connect-timeout 2 --max-time 4 "https://ipinfo.io/$ip/json$tok")
    cc=$(json_get "$j" country); city=$(json_get "$j" city); org=$(json_get "$j" org)
    if [ -z "$cc" ]; then
        j=$(ccurl --connect-timeout 2 --max-time 4 "http://ip-api.com/json/$ip?fields=status,countryCode,city,as,isp")
        cc=$(json_get "$j" countryCode); city=$(json_get "$j" city); org=$(json_get "$j" as)
        [ -z "$org" ] && org=$(json_get "$j" isp)
    fi
    if [ -z "$cc" ]; then
        j=$(ccurl --connect-timeout 2 --max-time 4 "https://api.ip.sb/geoip/$ip")
        cc=$(json_get "$j" country_code); city=$(json_get "$j" city)
        asn=$(json_get "$j" asn); org=$(json_get "$j" asn_organization)
        [ -n "$asn" ] && org="AS$asn $org"
    fi
    [ -z "$cc" ] && { echo "??||"; return 0; }
    org=$(clean_org "$org")
    cache_write "$f" "$cc|$city|$org"
    printf '%s|%s|%s\n' "$cc" "$city" "$org"
}

# 解析 ip-api.com/batch 返回的 JSON 数组并输出 "ip|cc|city|org" 多行
geo_batch_parse() {
    local line q st cc city org
    printf '%s\n' "$1" | tr -d '\r\n' | tr '{' '\n' | while read -r line || [ -n "$line" ]; do
        case "$line" in *\"query\"*) ;; *) continue ;; esac
        st=$(json_get "$line" status)
        [ "$st" = "success" ] || continue
        q=$(json_get "$line" query)
        cc=$(json_get "$line" countryCode)
        city=$(json_get "$line" city)
        org=$(json_get "$line" as)
        [ -z "$org" ] && org=$(json_get "$line" isp)
        org=$(clean_org "$org")
        [ -n "$q" ] && [ -n "$cc" ] && printf '%s|%s|%s|%s\n' "$q" "$cc" "$city" "$org"
    done
}

# 批量预取多个 IP 的归属地（ip-api.com/batch 一次查最多 100 个，失败时并发回退）
geo_prefetch_batch() { # 参数: IP 列表（换行或空格分隔）
    local ips=() miss=() ip f payload chunk resp cnt=0 i line q cc city org
    for ip in $1; do
        is_ip "$ip" || continue
        is_private "$ip" && continue
        f=$(geo_cache_file "$ip")
        [ -s "$f" ] && continue
        ips+=("$ip")
    done
    [ ${#ips[@]} -eq 0 ] && return 0

    # 每 95 个 IP 组装一次批量请求
    chunk=""
    for ip in "${ips[@]}"; do
        chunk="${chunk}${chunk:+,}\"$ip\""
        cnt=$((cnt + 1))
        if [ "$cnt" -ge 95 ]; then
            resp=$(ccurl --connect-timeout 3 --max-time 6 -X POST -H 'Content-Type: application/json' \
                -d "[$chunk]" "http://ip-api.com/batch?fields=query,status,countryCode,city,as,isp")
            if [ -n "$resp" ]; then
                geo_batch_parse "$resp" | while IFS='|' read -r q cc city org; do
                    [ -n "$q" ] && cache_write "$(geo_cache_file "$q")" "$cc|$city|$org"
                done
            fi
            chunk=""; cnt=0
        fi
    done
    if [ "$cnt" -gt 0 ]; then
        resp=$(ccurl --connect-timeout 3 --max-time 6 -X POST -H 'Content-Type: application/json' \
            -d "[$chunk]" "http://ip-api.com/batch?fields=query,status,countryCode,city,as,isp")
        if [ -n "$resp" ]; then
            geo_batch_parse "$resp" | while IFS='|' read -r q cc city org; do
                [ -n "$q" ] && cache_write "$(geo_cache_file "$q")" "$cc|$city|$org"
            done
        fi
    fi

    # 兜底：若批量接口有漏网 IP，并发回退单查
    for ip in "${ips[@]}"; do
        f=$(geo_cache_file "$ip")
        [ -s "$f" ] || miss+=("$ip")
    done
    if [ ${#miss[@]} -gt 0 ]; then
        i=0
        for ip in "${miss[@]}"; do
            ( ip_geo "$ip" >/dev/null ) </dev/null >/dev/null 2>&1 &
            i=$((i + 1))
            if [ $((i % 8)) -eq 0 ]; then wait; fi
        done
        wait
    fi
}

geo_brief() { # "US Los Angeles | AS906 DMIT"
    local g cc city org
    g=$(ip_geo "$1")
    IFS='|' read -r cc city org <<EOF
$g
EOF
    printf '%s' "${cc}${city:+ $city}${org:+ | $org}"
}

# ---------------------------- 分析引擎 ----------------------------
# DNS 轻量本地判定（不发起 GeoIP 请求）-> 输出: ""|fakeip|hosts|unlock|need_geo
detect_dns_fast() {
    local d="$1" lo="$2" doh="$3"
    [ -z "$lo" ] && return 0
    is_ip "$d" && return 0
    if is_fakeip "$lo"; then echo "fakeip"; return 0; fi
    if [ -r /etc/hosts ] && awk -v d="$d" '$1 !~ /^#/ {for(i=2;i<=NF;i++) if($i==d) f=1} END{exit !f}' /etc/hosts; then
        echo "hosts"; return 0
    fi
    [ -z "$doh" ] && return 0
    [ "$lo" = "$doh" ] && return 0
    if is_private "$lo"; then echo "unlock"; return 0; fi
    if is_ip4 "$lo" && [ "${lo%.*}" = "${doh%.*}" ]; then return 0; fi
    echo "need_geo"
}

# DNS GeoIP 对比判定（基于已缓存或即时 GeoIP）-> 输出: "unlock" 或 ""
detect_dns_geo() {
    local lo="$1" doh="$2" g1 g2 a1 a2 org1
    g1=$(ip_geo "$lo"); g2=$(ip_geo "$doh")
    a1=$(asn_of "${g1##*|}"); a2=$(asn_of "${g2##*|}")
    { [ -z "$a1" ] || [ -z "$a2" ] || [ "$a1" = "$a2" ]; } && return 0
    org1="${g1##*|}"
    if printf '%s' "$org1" | grep -Eiq "$CDN_RE"; then return 0; fi
    echo "unlock"
}

# 完整 DNS 判定 -> 设置 R_DNS: ""|fakeip|hosts|unlock
detect_dns() {
    local hint
    hint=$(detect_dns_fast "$1" "$R_LOCAL" "$R_DOH")
    if [ "$hint" = "need_geo" ]; then
        R_DNS=$(detect_dns_geo "$R_LOCAL" "$R_DOH")
    else
        R_DNS="$hint"
    fi
}

# 计算最终分流标记（需要 GeoIP 已可用）-> 输出 flag
compute_flag() {
    local dns="$1" code="$2" trace="$3" ex="$4" def="$5" dev="$6" ddev="$7" src="$8" dsrc="$9" g1 g2
    if [ "$dns" = "unlock" ]; then echo "unlock"
    elif [ "$dns" = "fakeip" ]; then echo "fakeip"
    elif [ "$dns" = "hosts" ]; then echo "hosts"
    elif [ "$code" = "000" ] && [ "$trace" != 1 ]; then echo "fail"
    elif [ -z "$ex" ]; then echo "unknown"
    elif [ -n "$def" ] && [ "$ex" != "$def" ]; then
        # 同网卡、同源地址、同 ASN：视为同一出口池（如 WARP 出口池轮换），不算分流
        if [ -z "$PROXY" ] && [ -n "$dev" ] && [ "$dev" = "$ddev" ] && [ "$src" = "$dsrc" ]; then
            g1=$(ip_geo "$ex"); g2=$(ip_geo "$def")
            if [ -n "$(asn_of "${g1##*|}")" ] && [ "$(asn_of "${g1##*|}")" = "$(asn_of "${g2##*|}")" ]; then
                echo "default"; return 0
            fi
        fi
        echo "split"
    else
        echo "default"
    fi
}

# 核心：分析一个域名在指定协议栈下的真实出口: analyze domain [4|6] [batch: 0|1]
analyze() {
    local d="$1" fam="$2" batch="${3:-0}" fo="" out tc ta t ip sf def ddev dsrc tip tfo hdr hdrf dohf dohfam="" dohpid=""
    R_DOMAIN="$d"; R_STACK=""; R_CODE="000"; R_LAT="-"; R_REMOTE=""; R_LOCAL=""; R_DOH=""
    R_EXIT=""; R_METHOD=""; R_FLAG=""; R_DEV=""; R_SRC=""; R_TLOC=""; R_WARP=""; R_COLO=""; R_DNS=""; R_TRACE=0
    if [ -n "$fam" ] && [ -z "$PROXY" ]; then fo="-$fam"; fi

    hdrf="$WORK/hdr_$$_$RANDOM"
    dohf="$WORK/doh_$$_$RANDOM"

    # 0) 并行发起公共 DoH 解析，与 HTTPS 探测重叠省时间
    if ! is_ip "$d"; then
        dohfam="${fam:-4}"
        ( dns_doh "$d" "$dohfam" > "$dohf" ) </dev/null 2>/dev/null &
        dohpid=$!
    fi

    # 1) HTTPS 轻量 HEAD 探测（仅拿状态码、对端 IP、延迟与响应头，不下载正文）
    local crc=0
    out=$(ccurl ${fo:+"$fo"} -I -D "$hdrf" -o /dev/null -w '%{http_code}|%{remote_ip}|%{time_connect}|%{time_appconnect}' "https://$d/") || crc=$?
    IFS='|' read -r R_CODE R_REMOTE tc ta <<EOF
$out
EOF
    case "$R_CODE" in ''|*[!0-9]*) R_CODE="000" ;; esac
    # 极少数站点禁止 HEAD 主动断开时回退一次轻量 Range GET；超时(28)/解析失败(6)/拒连(7)不重复等
    if [ "$R_CODE" = "000" ] && [ "$crc" != 28 ] && [ "$crc" != 6 ] && [ "$crc" != 7 ]; then
        out=$(ccurl ${fo:+"$fo"} -r 0-2048 -D "$hdrf" -o /dev/null -w '%{http_code}|%{remote_ip}|%{time_connect}|%{time_appconnect}' "https://$d/")
        IFS='|' read -r R_CODE R_REMOTE tc ta <<EOF
$out
EOF
        case "$R_CODE" in ''|*[!0-9]*) R_CODE="000" ;; esac
    fi
    hdr=$(cat "$hdrf" 2>/dev/null); rm -f "$hdrf"
    if [ -n "$PROXY" ]; then R_REMOTE=""; tc="$ta"; fi
    if [ "$R_CODE" != "000" ] && [ -n "$tc" ]; then
        R_LAT=$(awk -v t="$tc" 'BEGIN{printf "%dms", t*1000}')
    fi

    # 2) 协议栈
    if [ -n "$fam" ]; then R_STACK="v$fam"
    elif is_ip6 "$R_REMOTE"; then R_STACK="v6"
    elif is_ip4 "$R_REMOTE"; then R_STACK="v4"; fi
    sf="${R_STACK#v}"

    # 3) DNS：本机解析 vs 公共 DoH
    if [ -z "$PROXY" ] && [ -n "$R_REMOTE" ]; then
        R_LOCAL="$R_REMOTE"
    elif [ -n "$sf" ]; then
        R_LOCAL=$(dns_local "$d" "$sf")
    else
        R_LOCAL=$(dns_local "$d" 4); [ -z "$R_LOCAL" ] && R_LOCAL=$(dns_local "$d" 6)
    fi
    if [ -z "$R_STACK" ]; then
        if is_ip6 "$R_LOCAL"; then R_STACK="v6"; elif is_ip4 "$R_LOCAL"; then R_STACK="v4"; fi
        sf="${R_STACK#v}"
    fi
    if [ -n "$dohpid" ]; then wait "$dohpid" 2>/dev/null; fi
    if is_ip "$d"; then
        R_DOH="$d"
    elif [ -n "$sf" ] && [ "$sf" != "$dohfam" ]; then
        R_DOH=$(dns_doh "$d" "$sf")
    else
        R_DOH=$(cat "$dohf" 2>/dev/null)
    fi
    rm -f "$dohf"

    if [ "$batch" = 1 ]; then
        R_DNS=$(detect_dns_fast "$d" "$R_LOCAL" "$R_DOH")
    else
        detect_dns "$d"
    fi

    # 4) 目标站 Trace 直测（批量模式仅在响应头含 Cloudflare 特征时请求，大幅提速）
    if ! is_ip "$d" && [ "$R_CODE" != "000" ]; then
        if [ "$batch" != 1 ] || is_cf_hdr "$hdr"; then
            tfo=""; if [ -z "$PROXY" ] && [ -n "$sf" ]; then tfo="-$sf"; fi
            t=$(lcurl ${tfo:+"$tfo"} "https://$d/cdn-cgi/trace")
            case "$t" in
                *fl=*)
                    ip=$(trace_field "$t" ip)
                    if is_ip "$ip"; then
                        R_EXIT="$ip"; R_TRACE=1; R_METHOD="Trace直测"
                        R_TLOC=$(trace_field "$t" loc); R_WARP=$(trace_field "$t" warp); R_COLO=$(trace_field "$t" colo)
                        if [ -z "$fam" ] && [ -z "$PROXY" ]; then
                            if is_ip6 "$ip"; then R_STACK="v6"; else R_STACK="v4"; fi
                            sf="${R_STACK#v}"
                        fi
                    fi
                    ;;
            esac
        fi
    fi

    # 5) 内核路由追踪
    tip="$R_LOCAL"; [ -z "$tip" ] && tip="$R_DOH"
    if [ -z "$PROXY" ] && [ -n "$tip" ] && route_get "$tip"; then R_DEV="$RT_DEV"; R_SRC="$RT_SRC"; fi

    # 批量模式：不在此处触发外网 GeoIP / 网卡出口查询，交由主进程批量汇总执行
    if [ "$batch" = 1 ]; then return 0; fi

    if [ "$sf" = 6 ]; then def="$DEF6"; ddev="$DEFDEV6"; dsrc="$DEFSRC6"; else def="$DEF4"; ddev="$DEFDEV4"; dsrc="$DEFSRC4"; fi
    [ -n "$PROXY" ] && def="$PROXY_EXIT"

    # 6) 无法直测时进行推断
    if [ "$R_TRACE" != 1 ]; then
        if [ -n "$PROXY" ]; then
            R_EXIT="$PROXY_EXIT"; R_METHOD="代理出口*"
        elif [ "$R_DNS" = "fakeip" ]; then
            R_METHOD="FakeIP*"
        elif [ "$R_DNS" = "unlock" ]; then
            R_EXIT="$R_LOCAL"; R_METHOD="DNS解锁*"
        elif [ -z "$tip" ]; then
            R_METHOD="解析失败"
        elif [ -z "$R_DEV" ] || [ "$R_DEV" = "$ddev" ]; then
            R_EXIT="$def"; R_METHOD="默认路由*"
        else
            R_EXIT=$(exit_by_dev "$R_DEV" "$R_SRC" "${sf:-4}"); R_METHOD="路由:${R_DEV}*"
        fi
    fi

    # 7) 分流标记
    R_FLAG=$(compute_flag "$R_DNS" "$R_CODE" "$R_TRACE" "$R_EXIT" "$def" "$R_DEV" "$ddev" "$R_SRC" "$dsrc")
}

flag_text() {
    case "$1" in
        split)   printf '%s' "${Y}${W}[分流]${N}" ;;
        unlock)  printf '%s' "${M}${W}[DNS解锁]${N}" ;;
        hosts)   printf '%s' "${M}[hosts]${N}" ;;
        fakeip)  printf '%s' "${C}[透明代理]${N}" ;;
        fail)    printf '%s' "${R}[不可达]${N}" ;;
        unknown) printf '%s' "${D}[未知]${N}" ;;
        *)       printf '%s' "${G}[默认]${N}" ;;
    esac
}

code_color() {
    case "$1" in
        2*|3*) printf '%s' "$G" ;;
        000)   printf '%s' "$R" ;;
        *)     printf '%s' "$Y" ;;
    esac
}

# ---------------------------- 环境初始化 ----------------------------
cleanup() {
    [ -n "$WORK" ] && [ -d "$WORK" ] && rm -rf "$WORK"
}

on_int() {
    local p
    p=$(jobs -p 2>/dev/null)
    [ -n "$p" ] && kill $p 2>/dev/null
    printf '\n'
    cleanup
    exit 130
}

check_deps() {
    local miss=""
    for c in curl awk sed grep tr; do have "$c" || miss="$miss $c"; done
    if [ -n "$miss" ]; then
        err "缺少必要命令:$miss"
        if have apt-get; then echo "  请执行: apt-get install -y curl gawk sed grep coreutils"
        elif have dnf; then echo "  请执行: dnf install -y curl gawk sed grep coreutils"
        elif have yum; then echo "  请执行: yum install -y curl gawk sed grep coreutils"
        elif have apk; then echo "  请执行: apk add curl"
        elif have pacman; then echo "  请执行: pacman -Sy curl"
        elif have zypper; then echo "  请执行: zypper install curl"
        elif have opkg; then echo "  请执行: opkg update && opkg install curl"
        fi
        exit 1
    fi
    have ip && HAS_IP_CMD=1
}

init_env() {
    WORK=$(mktemp -d 2>/dev/null || mktemp -d -t cs.XXXXXX) || die "无法创建临时目录"
    trap cleanup EXIT
    trap on_int INT TERM
    if ! mkdir -p "$GEO_CACHE" 2>/dev/null || [ ! -w "$GEO_CACHE" ]; then GEO_CACHE="$WORK"; fi
    find "$GEO_CACHE" -type f -name 'geo_*' -mtime +1 -exec rm -f {} \; 2>/dev/null
    # 自动识别代理环境变量
    if [ -z "$PROXY" ]; then
        PROXY="${https_proxy:-${HTTPS_PROXY:-${all_proxy:-${ALL_PROXY:-}}}}"
        [ -n "$PROXY" ] && PROXY_FROM_ENV=1
    fi
    build_curl
}

init_defaults() {
    [ -t 2 ] && printf '%s' "${D}正在获取本机出口信息...${N}" >&2
    if [ -n "$PROXY" ]; then
        PROXY_EXIT=$(get_ip_any)
        if is_ip6 "$PROXY_EXIT"; then DEF6="$PROXY_EXIT"; else DEF4="$PROXY_EXIT"; fi
    else
        local try6=1
        if [ "$HAS_IP_CMD" = 1 ] && ! ip -6 route get 2001:4860:4860::8888 >/dev/null 2>&1; then try6=0; fi
        [ "$IP_MODE" = 4 ] && try6=0
        ( get_ip 4 > "$WORK/def4" ) &
        [ "$try6" = 1 ] && ( get_ip 6 > "$WORK/def6" ) &
        wait
        DEF4=$(cat "$WORK/def4" 2>/dev/null); DEF6=$(cat "$WORK/def6" 2>/dev/null)
        if route_get 8.8.8.8; then DEFDEV4="$RT_DEV"; DEFSRC4="$RT_SRC"; fi
        if route_get 2001:4860:4860::8888; then DEFDEV6="$RT_DEV"; DEFSRC6="$RT_SRC"; fi
    fi
    [ -n "$DEF4" ] && ( ip_geo "$DEF4" >/dev/null ) &
    [ -n "$DEF6" ] && ( ip_geo "$DEF6" >/dev/null ) &
    wait
    [ -t 2 ] && printf '\r\033[K' >&2
}

os_name() {
    local n=""
    if [ -r /etc/os-release ]; then n=$(. /etc/os-release 2>/dev/null; printf '%s' "${PRETTY_NAME:-$NAME}"); fi
    if [ -z "$n" ] && [ -r /etc/openwrt_release ]; then n=$(. /etc/openwrt_release 2>/dev/null; printf '%s' "$DISTRIB_DESCRIPTION"); fi
    [ -z "$n" ] && n=$(uname -s)
    printf '%s' "$n"
}

dns_servers() {
    local s
    s=$(awk '/^nameserver/{print $2}' /etc/resolv.conf 2>/dev/null | head -n 3 | tr '\n' ' ')
    case "$s" in
        *127.0.0.53*) s="$s(systemd-resolved)" ;;
    esac
    printf '%s' "${s:-未知}"
}

print_header() {
    dline
    printf '  %s\n' "${W}${C}cs v${VERSION}${N}  ${W}VPS 真实出口分流检测${N}"
    dline
    printf '  %s %s\n' "$(pad "主机" 10)" "$(hostname 2>/dev/null || uname -n) | $(os_name) | $(uname -m)"
    if [ -n "$PROXY" ]; then
        printf '  %s %s\n' "$(pad "代理模式" 10)" "${Y}${PROXY}${N}${PROXY_FROM_ENV:+ (来自环境变量)}"
        printf '  %s %s\n' "$(pad "代理出口" 10)" "${C}${PROXY_EXIT:-获取失败}${N}  ${PROXY_EXIT:+$(geo_brief "$PROXY_EXIT")}"
    else
        if [ -n "$DEF4" ]; then
            printf '  %s %s\n' "$(pad "IPv4 出口" 10)" "${C}${DEF4}${N}  $(geo_brief "$DEF4")${DEFDEV4:+  ${D}[$DEFDEV4]${N}}"
        else
            printf '  %s %s\n' "$(pad "IPv4 出口" 10)" "${D}无${N}"
        fi
        if [ -n "$DEF6" ]; then
            printf '  %s %s\n' "$(pad "IPv6 出口" 10)" "${C}${DEF6}${N}  $(geo_brief "$DEF6")${DEFDEV6:+  ${D}[$DEFDEV6]${N}}"
        else
            printf '  %s %s\n' "$(pad "IPv6 出口" 10)" "${D}无${N}"
        fi
    fi
    printf '  %s %s\n' "$(pad "本机 DNS" 10)" "$(dns_servers)"
    [ "$HAS_IP_CMD" = 1 ] || printf '  %s %s\n' "$(pad "提示" 10)" "${Y}未检测到 ip 命令，内核路由追踪不可用${N}"
    line
}

# ---------------------------- 单域名详细报告 ----------------------------
kv() { printf '  %s : %s\n' "$(pad "$1" 10)" "$2"; }

method_desc() {
    case "$1" in
        Trace直测)  printf '%s' "${G}Trace 直测${N}（目标站直接回显访客 IP，结果最可靠）" ;;
        DNS解锁*)   printf '%s' "${M}DNS 解锁推断${N}（流量被本机 DNS 指向解锁服务器，出口约等于解锁机）" ;;
        默认路由*)  printf '%s' "${Y}路由推断${N}（内核走默认网卡，出口 = 本机默认出口）" ;;
        路由:*)     printf '%s' "${Y}路由推断${N}（内核走 ${R_DEV} 网卡，已绑定该网卡实测出口）" ;;
        代理出口*)  printf '%s' "${Y}代理推断${N}（目标站无回显，显示代理通道默认出口）" ;;
        FakeIP*)    printf '%s' "${C}FakeIP 透明代理${N}（流量被 TUN/透明代理接管，目标站无回显，无法反查落地 IP）" ;;
        *)          printf '%s' "$1" ;;
    esac
}

dns_verdict() {
    case "$R_DNS" in
        fakeip) printf '%s' "${C}FakeIP 地址，流量被透明代理/TUN 接管${N}" ;;
        hosts)  printf '%s' "${M}/etc/hosts 中指定了该域名${N}" ;;
        unlock) printf '%s' "${M}${W}本机解析与公共 DNS 不同网络 -> 疑似 DNS 解锁/劫持${N}"
                printf '\n  %s   %s' "$(pad "" 10)" "${D}本机: $(geo_brief "$R_LOCAL")  |  公共: $(geo_brief "$R_DOH")${N}" ;;
        *)      if [ -z "$R_LOCAL" ]; then printf '%s' "${R}本机解析失败${N}"
                elif [ "$R_LOCAL" = "$R_DOH" ] || [ -z "$R_DOH" ]; then printf '%s' "${G}一致，未发现 DNS 分流${N}"
                else printf '%s' "${G}不同但属于正常 CDN 调度${N}"; fi ;;
    esac
}

print_detail() {
    local label def g
    if [ -n "$PROXY" ]; then label="代理通道"; def="$PROXY_EXIT"
    elif [ "$R_STACK" = v6 ]; then label="IPv6"; def="$DEF6"
    elif [ "$R_STACK" = v4 ]; then label="IPv4"; def="$DEF4"
    else label="自动"; def="$DEF4"; fi
    printf '\n%s\n' "${W}${B}>> ${label} 链路${N}"
    kv "HTTPS连接" "$(code_color "$R_CODE")HTTP ${R_CODE}${N} | 对端 ${R_REMOTE:--} | 延迟 ${R_LAT}"
    kv "DNS解析" "本机 ${R_LOCAL:--}  /  公共DoH ${R_DOH:--}"
    kv "DNS判定" "$(dns_verdict)"
    if [ -n "$R_DEV" ]; then kv "内核路由" "网卡 ${W}${R_DEV}${N}  源地址 ${R_SRC:--}"; fi
    if [ "$R_TRACE" = 1 ]; then
        kv "目标站回显" "${G}${R_EXIT}${N}  (地区 ${R_TLOC:--} | CF节点 ${R_COLO:--} | WARP=${R_WARP:-off})"
    else
        kv "目标站回显" "${D}不支持（非 Cloudflare 站点或请求失败），改用推断${N}"
    fi
    if [ -n "$R_EXIT" ]; then
        g=$(geo_brief "$R_EXIT")
        kv "真实出口" "${C}${W}${R_EXIT}${N}  ${g}"
    else
        kv "真实出口" "${D}未知${N}"
    fi
    kv "判定方式" "$(method_desc "$R_METHOD")"
    case "$R_FLAG" in
        split)   kv "分流结论" "$(flag_text split)  与默认出口 ${def:--} 不同，命中分流规则" ;;
        default) kv "分流结论" "$(flag_text default)  与默认出口相同，未走特殊分流" ;;
        *)       kv "分流结论" "$(flag_text "$R_FLAG")" ;;
    esac
    CONCLUSION="${CONCLUSION}    ${label} -> ${C}${R_EXIT:-未知}${N}  $( [ -n "$R_EXIT" ] && geo_brief "$R_EXIT")  $(flag_text "$R_FLAG")
"
}

report_single() {
    local d="$1" fams="" f l4 o4 l6 o6 pref
    CONCLUSION=""
    printf '\n%s\n' "${W}[目标] ${C}${d}${N}"
    if [ -n "$PROXY" ]; then
        fams="auto"
    elif [ -n "$IP_MODE" ]; then
        fams="$IP_MODE"
    else
        l4=$(dns_local "$d" 4); l6=$(dns_local "$d" 6)
        if [ -n "$DEF4" ] && [ -n "$l4" ]; then fams="4"; fi
        if [ -n "$DEF6" ] && [ -n "$l6" ]; then fams="$fams 6"; fi
        if [ -z "$fams" ]; then
            o4=$(dns_doh "$d" 4); o6=$(dns_doh "$d" 6)
            [ -n "$o4$l4" ] && fams="4"
            [ -n "$DEF6" ] && [ -n "$o6" ] && fams="$fams 6"
            [ -z "$fams" ] && fams="auto"
        fi
    fi
    for f in $fams; do
        [ "$f" = auto ] && f=""
        analyze "$d" "$f" 0
        print_detail
    done
    printf '\n'
    dline
    printf '  %s\n' "${W}[结论] 访问 ${C}${d}${N}${W} 的真实出口${N}"
    printf '%s' "$CONCLUSION"
    case "$fams" in
        *4*6*)
            pref=$(ccurl -I -o /dev/null --max-time 4 -w '%{remote_ip}' "https://$d/")
            if is_ip6 "$pref"; then printf '    %s\n' "${D}系统访问该站默认优先使用: IPv6${N}"
            elif is_ip4 "$pref"; then printf '    %s\n' "${D}系统访问该站默认优先使用: IPv4${N}"; fi
            ;;
    esac
    dline
}

# ---------------------------- 批量测试 ----------------------------
emit_raw() { # idx cat name (阶段 1 输出，不触发 GeoIP)
    printf '%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s\n' \
        "$1" "$2" "$3" "$R_DOMAIN" "$R_STACK" "$R_EXIT" "$R_METHOD" "$R_CODE" "$R_LAT" "$R_DNS" "$R_LOCAL" "$R_DOH" "$R_DEV" "$R_SRC" "$R_TRACE"
}

progress() { # dir total
    [ -t 2 ] || return 0
    local n
    n=$(ls "$1" 2>/dev/null | grep -c '\.res$')
    printf '\r  %s %d/%d ' "${C}测试中...${N}" "$n" "$2" >&2
}

# 统计当前 shell 仍在运行的后台任务数（在当前 shell 执行 jobs，避免子 shell 差异）-> _RJ
running_jobs() {
    jobs -rp > "$WORK/.jobs" 2>/dev/null
    _RJ=$(wc -l < "$WORK/.jobs" | tr -d ' ')
    [ -z "$_RJ" ] && _RJ=0
}

run_batch() { # list(分类|名称|域名 多行)
    local list="$1" dir total i=0 cat name dom raw res ipset promote ip org cats c ew t0 elapsed
    local idx stack ex method code lat dhint lo doh dev src trace sf def ddev dsrc tip dns flag
    t0=$SECONDS
    dir="$WORK/batch_$RANDOM"; mkdir -p "$dir"
    list=$(printf '%s\n' "$list" | awk -F'|' 'NF>=3 && $3!=""')
    total=$(printf '%s\n' "$list" | grep -c '|')
    if [ "$total" -eq 0 ]; then warn "没有可测试的站点"; return 0; fi

    # 阶段 1：高并发网络探测（无外网 GeoIP 请求）
    while IFS='|' read -r cat name dom; do
        [ -z "$dom" ] && continue
        i=$((i + 1))
        while running_jobs && [ "$_RJ" -ge "$JOBS" ]; do progress "$dir" "$total"; nap; done
        progress "$dir" "$total"
        (
            analyze "$dom" "$IP_MODE" 1
            emit_raw "$i" "$cat" "$name" > "$dir/$i.tmp" && mv -f "$dir/$i.tmp" "$dir/$i.res"
        ) </dev/null >/dev/null 2>&1 &
    done <<EOF
$list
EOF
    while running_jobs && [ "$_RJ" -gt 0 ]; do progress "$dir" "$total"; nap; done
    wait

    raw=$(cat "$dir"/*.res 2>/dev/null | sort -t'|' -k1,1n)

    # 阶段 2a：对命中非默认网卡的唯一 (dev, src, fam) 并发查一次出口 IP
    if [ -z "$PROXY" ]; then
        local extdevs
        extdevs=$(printf '%s\n' "$raw" | awk -F'|' -v d4="$DEFDEV4" -v d6="$DEFDEV6" '
            $15!="1" && $13!="" && $10!="fakeip" && $10!="hosts" {
                sf=($5=="v6"?"6":"4"); dd=(sf=="6"?d6:d4);
                if ($13!=dd && !seen[$13"|"sf]++) print $13"|"$14"|"sf
            }')
        if [ -n "$extdevs" ]; then
            while IFS='|' read -r dev src sf; do
                [ -z "$dev" ] && continue
                ( exit_by_dev "$dev" "$src" "$sf" >/dev/null ) </dev/null >/dev/null 2>&1 &
            done <<EOF
$extdevs
EOF
            wait
        fi
    fi

    # 阶段 2b：收集所有待查 IP，一次性批量预取归属地与 ASN
    [ -t 2 ] && printf '\r\033[K  %s' "${C}批量查询 IP 归属地...${N}" >&2
    ipset=$(printf '%s\n' "$raw" | awk -F'|' '
        {
            if ($6!="") print $6
            if ($10=="need_geo" || $10=="unlock") { if ($11!="") print $11; if ($12!="") print $12 }
        }'
        printf '%s\n%s\n' "$DEF4" "$DEF6"
        for f in "$WORK"/dev_*; do [ -s "$f" ] && { cat "$f"; echo; }; done
    )
    ipset=$(printf '%s\n' "$ipset" | awk 'NF && !s[$0]++')
    geo_prefetch_batch "$ipset"
    [ -t 2 ] && printf '\r\033[K' >&2

    # 阶段 3：利用本地缓存纯内存完成最终分流判定
    res=""
    while IFS='|' read -r idx cat name dom stack ex method code lat dhint lo doh dev src trace; do
        [ -z "$dom" ] && continue
        sf="${stack#v}"
        if [ "$sf" = 6 ]; then def="$DEF6"; ddev="$DEFDEV6"; dsrc="$DEFSRC6"; else def="$DEF4"; ddev="$DEFDEV4"; dsrc="$DEFSRC4"; fi
        [ -n "$PROXY" ] && def="$PROXY_EXIT"

        if [ "$dhint" = "need_geo" ]; then dns=$(detect_dns_geo "$lo" "$doh"); else dns="$dhint"; fi
        tip="$lo"; [ -z "$tip" ] && tip="$doh"

        if [ "$trace" != 1 ]; then
            if [ -n "$PROXY" ]; then
                ex="$PROXY_EXIT"; method="代理出口*"
            elif [ "$dns" = "fakeip" ]; then
                ex=""; method="FakeIP*"
            elif [ "$dns" = "unlock" ]; then
                ex="$lo"; method="DNS解锁*"
            elif [ -z "$tip" ]; then
                ex=""; method="解析失败"
            elif [ -z "$dev" ] || [ "$dev" = "$ddev" ]; then
                ex="$def"; method="默认路由*"
            else
                ex=$(exit_by_dev "$dev" "$src" "${sf:-4}"); method="路由:${dev}*"
            fi
        fi

        flag=$(compute_flag "$dns" "$code" "$trace" "$ex" "$def" "$dev" "$ddev" "$src" "$dsrc")
        res="${res}${idx}|${cat}|${name}|${dom}|${stack}|${ex}|${method}|${code}|${lat}|${flag}|${lo}|${doh}
"
    done <<EOF
$raw
EOF

    # 多个不同品牌的域名被本机 DNS 指向同一个非 CDN 地址 -> 判定为 DNS 解锁
    promote=$(printf '%s\n' "$res" | awk -F'|' '$11!="" && $11!=$12 && $10!="unlock" && $10!="fakeip" {
        n=split($4,a,"."); s=a[n-1]"."a[n]; if(!seen[$11"|"s]++) cnt[$11]++ } END{for(k in cnt) if(cnt[k]>=2) print k}')
    for ip in $promote; do
        is_private "$ip" && continue
        org=$(ip_geo "$ip"); org="${org##*|}"
        printf '%s' "$org" | grep -Eiq "$CDN_RE" && continue
        res=$(printf '%s\n' "$res" | awk -F'|' -v OFS='|' -v ip="$ip" \
            '$11==ip && $10!="unlock" { if($7!="Trace直测"){$6=ip; $7="DNS解锁*"} $10="unlock" } {print}')
    done

    ew=$(printf '%s\n' "$res" | awk -F'|' 'BEGIN{m=15} length($6)>m{m=length($6)} END{print m}')
    cats=$(printf '%s\n' "$res" | awk -F'|' 'NF>=3 && !s[$2]++{print $2}')
    for c in $cats; do
        printf '\n%s\n' "${W}${B}[ $(cat_title "$c") ]${N}"
        printf '  %s%s %s %s %s %s %s %s %s%s\n' "$D" "$(pad "站点" 16)" "$(pad "栈" 3)" "$(pad "出口IP" "$ew")" \
            "$(pad "地区" 4)" "$(pad "运营商/ASN" 26)" "$(pad "检测方式" 12)" "$(pad "状态" 4)" "$(pad "延迟" 7)" "标记$N"
        printf '%s\n' "$res" | awk -F'|' -v c="$c" '$2==c' | while IFS='|' read -r _ _ name dom stack ex method code lat flag _ _; do
            local g cc city org2
            g=$(ip_geo "$ex"); IFS='|' read -r cc city org2 <<EOF
$g
EOF
            [ ${#org2} -gt 26 ] && org2="${org2:0:24}.."
            printf '  %s %-3s %s %-4s %s %s %s %-7s %s\n' \
                "$(pad "$name" 16)" "${stack:--}" "${C}$(pad "${ex:--}" "$ew")${N}" "${cc:--}" "$(pad "${org2:--}" 26)" \
                "$(pad "${method:--}" 12)" "$(code_color "$code")$(pad "$code" 4)${N}" "$lat" "$(flag_text "$flag")"
        done
    done

    # 汇总
    elapsed=$((SECONDS - t0))
    printf '\n'
    dline
    printf '  %s\n' "${W}[出口汇总]${N}"
    printf '%s\n' "$res" | awk -F'|' 'NF>=3 {k=($6==""?"未知":$6); if(!(k in n)){o[++m]=k} n[k]++; s[k]=s[k] (s[k]==""?"":", ") $3}
        END{for(i=1;i<=m;i++) print o[i] "|" n[o[i]] "|" s[o[i]]}' | while IFS='|' read -r ex cnt names; do
        local tag=""
        if [ -n "$PROXY" ] && [ "$ex" = "$PROXY_EXIT" ]; then tag=" ${D}(代理默认出口)${N}"
        elif [ "$ex" = "$DEF4" ] || [ "$ex" = "$DEF6" ]; then tag=" ${D}(本机默认出口)${N}"
        elif [ "$ex" != "未知" ]; then tag=" ${Y}(分流出口)${N}"; fi
        printf '  %s %s%s\n' "${C}${W}$(pad "$ex" "$ew")${N}" "$( [ "$ex" != "未知" ] && geo_brief "$ex")" "$tag"
        printf '    %s\n' "${D}<- ($cnt) $names${N}"
    done
    local ns nu nf
    ns=$(printf '%s\n' "$res" | awk -F'|' '$10=="split"' | grep -c '|')
    nu=$(printf '%s\n' "$res" | awk -F'|' '$10=="unlock"||$10=="hosts"' | grep -c '|')
    nf=$(printf '%s\n' "$res" | awk -F'|' '$10=="fail"' | grep -c '|')
    line
    printf '  共 %s 个站点 (耗时 %ss) | %s %s 个 | %s %s 个 | %s %s 个\n' \
        "$total" "$elapsed" "$(flag_text split)" "$ns" "$(flag_text unlock)" "$nu" "$(flag_text fail)" "$nf"
    printf '  %s\n' "${D}说明: 检测方式带 * 为推断结果；Trace直测 为目标站直接回显，最可靠。状态 403 多为站点反爬/风控，不代表被封锁。${N}"
    dline
}

cat_list() { printf '%s\n' "$SITES" | awk -F'|' 'NF>=3 && !s[$1]++{print $1}'; }

run_cats() { # "ai,stream" 或 "all"
    local spec="$1" list="" c part
    if [ "$spec" = "all" ]; then
        list="$SITES"
    else
        for c in $(printf '%s' "$spec" | tr ',' ' '); do
            part=$(printf '%s\n' "$SITES" | awk -F'|' -v c="$c" '$1==c')
            if [ -z "$part" ]; then warn "未知分类: $c （可用: $(cat_list | tr '\n' ' ')）"; continue; fi
            list="$list
$part"
        done
    fi
    run_batch "$list"
}

run_domains() { # 多个域名批量
    local list="" d
    for d in "$@"; do list="$list
custom|$d|$d"; done
    run_batch "$list"
}

# ---------------------------- 站点加载 / 列表 ----------------------------
load_sites() {
    SITES=$(builtin_sites)
    if [ -r "$SITES_CONF" ]; then
        local custom
        custom=$(awk -F'|' '
            /^[[:space:]]*#/ || /^[[:space:]]*$/ {next}
            { for(i=1;i<=NF;i++){gsub(/^[ \t\r]+|[ \t\r]+$/,"",$i)} }
            NF==2 && $2!="" {print $1"|"$2"|"$2; next}
            NF>=3 && $3!="" {print $1"|"$2"|"$3}' "$SITES_CONF")
        [ -n "$custom" ] && SITES="$SITES
$custom"
    fi
}

list_sites() {
    local c
    for c in $(cat_list); do
        printf '\n%s  %s\n' "${W}[$(cat_title "$c")]${N}" "${D}(-c $c)${N}"
        printf '%s\n' "$SITES" | awk -F'|' -v c="$c" '$1==c{printf "    %-18s %s\n", $2, $3}'
    done
    printf '\n%s\n' "${D}自定义站点: 编辑 $SITES_CONF ，格式: 分类|显示名|域名${N}"
}

# ---------------------------- 交互菜单 ----------------------------
test_one() {
    local d
    d=$(clean_domain "$1")
    if [ -z "$d" ] || ! valid_target "$d"; then err "无效的域名: $1"; return 1; fi
    report_single "$d"
}

menu() {
    local cats ch i n dm
    cats=($(cat_list))
    n=${#cats[@]}
    while true; do
        printf '\n%s\n' "${W}请选择测试项目：${N}"
        printf '  %s\n' "${G}1.${N} 输入域名测试"
        i=0
        while [ "$i" -lt "$n" ]; do
            printf '  %s %s\n' "${G}$((i + 2)).${N}" "$(cat_title "${cats[$i]}")"
            i=$((i + 1))
        done
        printf '  %s %s\n' "${G}$((n + 2)).${N}" "全部测试"
        printf '  %s %s\n' "${G}l.${N}" "查看内置站点清单"
        printf '  %s %s\n' "${G}0.${N}" "退出"
        printf '%s' "${W}请输入选项: ${N}"
        read -r ch || { printf '\n'; return 0; }
        case "$ch" in
            0|q|Q|exit) return 0 ;;
            1)
                while true; do
                    printf '%s' "${W}请输入要测试的域名或网址（直接回车返回菜单）: ${N}"
                    read -r dm || return 0
                    [ -z "$dm" ] && break
                    test_one "$dm"
                done
                ;;
            l|L) list_sites ;;
            *)
                if [[ $ch =~ ^[0-9]+$ ]]; then
                    if [ "$ch" -eq $((n + 2)) ]; then run_cats all
                    elif [ "$ch" -ge 2 ] && [ "$ch" -le $((n + 1)) ]; then run_cats "${cats[$((ch - 2))]}"
                    else warn "无效选项"; fi
                else
                    # 直接输入域名也可以
                    test_one "$ch"
                fi
                ;;
        esac
    done
}

# ---------------------------- 更新 / 卸载 ----------------------------
self_path() {
    local p
    p=$(command -v cs 2>/dev/null)
    case "$0" in */*) p="$0" ;; esac
    if have readlink; then p=$(readlink -f "$p" 2>/dev/null || printf '%s' "$p"); fi
    printf '%s' "$p"
}

do_update() {
    local self tmp newv
    have curl || die "需要 curl"
    self=$(self_path)
    tmp=$(mktemp 2>/dev/null || echo "/tmp/cs.$$")
    info "正在从 $RAW_URL/cs.sh 下载最新版本..."
    build_curl
    if ! ccurl -fL --max-time 60 "$RAW_URL/cs.sh" -o "$tmp"; then rm -f "$tmp"; die "下载失败，可尝试: CS_MIRROR=https://ghfast.top/ cs --update"; fi
    if ! grep -q 'CS_EXIT_CHECK_MARKER' "$tmp" || ! bash -n "$tmp" 2>/dev/null; then rm -f "$tmp"; die "下载内容校验失败"; fi
    newv=$(sed -n 's/^VERSION="\(.*\)"/\1/p' "$tmp" | head -n1)
    if [ "$newv" = "$VERSION" ]; then info "当前已是最新版本 v$VERSION"; rm -f "$tmp"; return 0; fi
    if cat "$tmp" > "$self" 2>/dev/null; then
        chmod +x "$self" 2>/dev/null
        info "更新成功: v$VERSION -> v$newv"
    else
        rm -f "$tmp"; die "无写入权限 ($self)，请使用 sudo cs --update"
    fi
    rm -f "$tmp"
}

do_uninstall() {
    local self ans
    self=$(self_path)
    printf '%s' "确认卸载 $self ? [y/N]: "
    read -r ans
    case "$ans" in y|Y|yes) ;; *) info "已取消"; return 0 ;; esac
    rm -f "$self" || die "删除失败，请使用 sudo cs --uninstall"
    rm -rf "$GEO_CACHE" 2>/dev/null
    info "已卸载 cs"
    if [ -d "$CONF_DIR" ]; then
        printf '%s' "是否同时删除自定义站点配置 $CONF_DIR ? [y/N]: "
        read -r ans
        case "$ans" in y|Y|yes) rm -rf "$CONF_DIR" && info "已删除配置" ;; esac
    fi
}

# ---------------------------- 参数解析 / 入口 ----------------------------
usage() {
    cat <<EOF
${W}cs v${VERSION}${N} - VPS 真实出口分流检测工具

${W}用法:${N}
  cs                         打开交互菜单
  cs <域名|网址>             详细检测单个网站的真实出口（支持粘贴完整网址）
  cs <域名1> <域名2> ...     批量检测多个网站
  cs -c <分类[,分类]>        按分类一键测试，如: cs -c ai,stream
  cs -a                      测试全部内置网站
  cs -l                      列出所有分类与站点

${W}选项:${N}
  -4 / -6                    仅测试 IPv4 / IPv6
  -x, --proxy <地址>         通过代理测试，如 socks5h://127.0.0.1:1080
                             (Xray/sing-box 按域名分流时，指定其本机入站端口)
  -j, --jobs <N>             批量并发数（默认 ${JOBS}）
  -t, --timeout <秒>         单请求超时（默认 ${TIMEOUT}）
  --no-color                 关闭彩色输出
  -u, --update               更新到最新版本
  --uninstall                卸载
  -v, --version              显示版本
  -h, --help                 显示帮助

${W}内置分类:${N} stream(流媒体) ai social(社交) bank(银行支付) tech(微软/苹果/谷歌) game(游戏/购物) cn(国内)
${W}自定义站点:${N} ${SITES_CONF}
${W}项目地址:${N} https://github.com/${REPO}
EOF
}

parse_args() {
    while [ $# -gt 0 ]; do
        case "$1" in
            -4) IP_MODE=4 ;;
            -6) IP_MODE=6 ;;
            -x|--proxy)    [ -n "$2" ] || die "$1 需要参数"; PROXY="$2"; shift ;;
            -c|--category) [ -n "$2" ] || die "$1 需要参数"; CATS="$2"; shift ;;
            -a|--all)      CATS="all" ;;
            -l|--list)     ACTION="list" ;;
            -j|--jobs)     [[ $2 =~ ^[0-9]+$ ]] && [ "$2" -gt 0 ] || die "$1 需要正整数"; JOBS="$2"; shift ;;
            -t|--timeout)  [[ $2 =~ ^[0-9]+$ ]] && [ "$2" -gt 0 ] || die "$1 需要正整数"; TIMEOUT="$2"; shift ;;
            --no-color)    USE_COLOR=0 ;;
            -u|--update)   ACTION="update" ;;
            --uninstall)   ACTION="uninstall" ;;
            -v|--version)  ACTION="version" ;;
            -h|--help)     ACTION="help" ;;
            --)            shift; while [ $# -gt 0 ]; do DOMAINS+=("$1"); shift; done; break ;;
            -*)            die "未知选项: $1 （cs -h 查看帮助）" ;;
            *)             DOMAINS+=("$1") ;;
        esac
        shift
    done
}

main() {
    setup_color
    parse_args "$@"
    setup_color
    case "$ACTION" in
        help)      usage; return 0 ;;
        version)   echo "cs v$VERSION"; return 0 ;;
        list)      load_sites; list_sites; return 0 ;;
        update)    do_update; return $? ;;
        uninstall) do_uninstall; return $? ;;
    esac

    check_deps
    load_sites
    init_env

    # 校验域名参数
    local cleaned=() d c
    for d in "${DOMAINS[@]}"; do
        c=$(clean_domain "$d")
        if [ -n "$c" ] && valid_target "$c"; then cleaned+=("$c"); else warn "忽略无效域名: $d"; fi
    done
    if [ ${#DOMAINS[@]} -gt 0 ] && [ ${#cleaned[@]} -eq 0 ]; then die "没有有效的域名"; fi

    init_defaults
    print_header

    if [ ${#cleaned[@]} -eq 1 ]; then
        report_single "${cleaned[0]}"
    elif [ ${#cleaned[@]} -gt 1 ]; then
        run_domains "${cleaned[@]}"
    elif [ -n "$CATS" ]; then
        run_cats "$CATS"
    else
        menu
    fi
    return 0
}

if [ "${CS_SOURCED:-0}" != "1" ]; then
    main "$@"
fi
