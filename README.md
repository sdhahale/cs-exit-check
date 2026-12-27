# cs-exit-check

> 一条 `cs` 命令，测出 VPS 访问任意网站时**真实走的是哪条分流、哪个出口 IP**。

服务器上配置了 WARP、WireGuard、多 IP 策略路由、DNS 解锁、透明代理等多种分流规则后，很难确认某个网站到底从哪个 IP 出去。`cs` 会从目标网站的角度检测真实出口，并内置流媒体、AI、社交、银行、微软/苹果/谷歌等常用网站，一键批量检测。

## ✨ 功能

- 🎯 **单站详细检测**：`cs xxx.com`，IPv4 / IPv6 分别给出真实出口、归属地、ASN、分流判定
- 🚀 **常用网站一键测试**：内置 7 大分类约 65 个知名站点，并发检测，表格输出 + 出口汇总
- 🔍 **四层检测引擎**：Trace 直测 → DNS 解锁检测 → 内核路由追踪 → 代理通道测试
- 🐧 **全 Linux 兼容**：Debian / Ubuntu / CentOS / RHEL / Rocky / Alma / Fedora / Alpine / Arch / openSUSE / OpenWrt
- 🪶 **零重依赖**：仅需 `bash` + `curl`（安装器自动补齐），无需 jq / python
- 📝 **可自定义站点**，支持 `--update` 一键更新

## 📦 一键安装

```bash
curl -fsSL https://raw.githubusercontent.com/sdhahale/cs-exit-check/main/install.sh | sh
```

没有 curl 的系统（如精简版 Debian）：

```bash
wget -qO- https://raw.githubusercontent.com/sdhahale/cs-exit-check/main/install.sh | sh
```

国内机器访问 GitHub 慢时使用加速：

```bash
curl -fsSL https://ghfast.top/https://raw.githubusercontent.com/sdhahale/cs-exit-check/main/install.sh | CS_MIRROR=https://ghfast.top/ sh
```

卸载：

```bash
cs --uninstall
# 或
curl -fsSL https://raw.githubusercontent.com/sdhahale/cs-exit-check/main/install.sh | sh -s -- uninstall
```

## 🚀 使用

```bash
cs                        # 交互菜单
cs chatgpt.com            # 详细检测单个网站（可直接粘贴完整网址）
cs netflix.com x.com      # 批量检测多个网站
cs -c ai                  # 测试 AI 分类
cs -c stream,social       # 测试多个分类
cs -a                     # 测试全部内置网站
cs -l                     # 查看所有分类与站点
cs -4 chatgpt.com         # 仅测 IPv4（-6 仅测 IPv6）
cs -x socks5h://127.0.0.1:1080 -c ai   # 通过本机代理入站测试
cs -j 20 -a               # 20 并发（默认 16 并发）
cs --update               # 更新
```

### 内置分类

| 代号 | 分类 | 站点 |
|---|---|---|
| `stream` | 🎬 流媒体 | Netflix、YouTube、Disney+、HBO Max、Prime Video、Hulu、Spotify、TikTok、Twitch、DAZN、Paramount+、Abema、Bilibili 国际、爱奇艺国际 |
| `ai` | 🤖 AI | ChatGPT、OpenAI API、Claude、Claude API、Gemini、Copilot、Perplexity、Grok、Midjourney、Poe、Hugging Face、Cursor |
| `social` | 💬 社交 | Facebook、Instagram、X、Telegram、WhatsApp、Discord、Reddit、LinkedIn、Threads |
| `bank` | 🏦 银行支付 | PayPal、Wise、Stripe、Revolut、Chase、Bank of America、Citi、HSBC、Wells Fargo、Visa、Mastercard |
| `tech` | 💻 微软/苹果/谷歌 | Microsoft、Microsoft 登录、Outlook、Xbox、Apple、iCloud、App Store、Google、Google Play、GitHub |
| `game` | 🎮 游戏/购物 | Steam、Epic Games、PlayStation、Amazon、eBay |
| `cn` | 🇨🇳 国内常用 | 百度、淘宝、QQ、哔哩哔哩、网易 |

### 自定义站点

编辑 `~/.config/cs/sites.conf`（参考 [sites.conf.example](sites.conf.example)）：

```text
# 分类|显示名|域名
mysite|我的网站|example.com
stream|Viu|www.viu.com
```

自定义分类会自动出现在交互菜单中，也可以 `cs -c mysite` 测试。

## 📖 输出示例

单站检测：

```text
[目标] chatgpt.com

>> IPv4 链路
  HTTPS连接  : HTTP 200 | 对端 104.18.32.47 | 延迟 2ms
  DNS解析    : 本机 104.18.32.47  /  公共DoH 104.18.32.47
  DNS判定    : 一致，未发现 DNS 分流
  内核路由   : 网卡 warp  源地址 172.16.0.2
  目标站回显 : 104.28.212.10  (地区 JP | CF节点 NRT | WARP=on)
  真实出口   : 104.28.212.10  JP Tokyo | AS13335 Cloudflare
  判定方式   : Trace 直测（目标站直接回显访客 IP，结果最可靠）
  分流结论   : [分流]  与默认出口 1.2.3.4 不同，命中分流规则
```

批量检测：

```text
[ AI ]
  站点             栈  出口IP           地区 运营商/ASN                 检测方式     状态 延迟    标记
  ChatGPT          v4  104.28.212.10    JP   AS13335 Cloudflare         Trace直测    200  2ms     [分流]
  Claude           v4  104.28.212.10    JP   AS13335 Cloudflare         Trace直测    403  3ms     [分流]
  Gemini           v4  1.2.3.4          US   AS906 DMIT                 默认路由*    200  1ms     [默认]
[ 流媒体 ]
  Netflix          v4  5.6.7.8          SG   AS9009 M247                DNS解锁*     200  35ms    [DNS解锁]

[出口汇总]
  104.28.212.10    JP Tokyo | AS13335 Cloudflare (分流出口)
    <- (2) ChatGPT, Claude
  1.2.3.4          US Los Angeles | AS906 DMIT (本机默认出口)
    <- (1) Gemini
```

## 🔬 检测原理

| 层级 | 方式 | 场景 | 可信度 |
|---|---|---|---|
| ① Trace 直测 | 请求 `https://域名/cdn-cgi/trace`，目标站直接返回它看到的访客 IP | Cloudflare 托管站点（ChatGPT、Claude、Discord 等大量站点） | ⭐⭐⭐ 绝对真实 |
| ② DNS 解锁检测 | 本机 DNS 与公共 DoH（1.1.1.1 / 8.8.8.8，直连 IP 防劫持）解析结果按 ASN 对比；多个品牌域名被指向同一非 CDN 地址也会判定为解锁 | DNS 解锁 / SNI Proxy | ⭐⭐⭐ |
| ③ 内核路由追踪 | `ip route get` 得到出口网卡与源地址，再绑定该网卡实测公网出口 | WARP、WireGuard、多 IP 策略路由 | ⭐⭐ |
| ④ 代理通道 | `-x` 参数或 `https_proxy` / `all_proxy` 环境变量 | Xray / sing-box 按域名分流 | ⭐⭐⭐（配合 ①） |

检测方式后带 `*` 表示推断结果。如果目标站不在 Cloudflare，又走了完全黑盒的透明代理，脚本会如实标注“未知/推断”，**不会伪造 IP**。

## ❓ 常见问题

**Q: 我的分流写在 Xray / sing-box 的路由规则里，为什么测出来都是默认出口？**
A: VPS 本机发出的请求默认不经过 Xray / sing-box，只有客户端连进来的流量才会走它们的路由规则。请在配置里加一个本机 socks 入站（如 `127.0.0.1:1080`），然后执行 `cs -x socks5h://127.0.0.1:1080 -c ai`。

**Q: 状态码显示 403 是被封了吗？**
A: 不一定。很多站点（如 ChatGPT、Claude）会对命令行请求返回 403 反爬页面，这不代表出口被封。判断出口请看 IP 和地区。

**Q: 透明代理 / TUN 模式显示“🌀透明代理”？**
A: 说明本机 DNS 返回了 FakeIP（198.18.x.x），流量被代理接管。Cloudflare 站点仍能 Trace 直测出真实出口；其他站点无法从目标站反查落地 IP。

**Q: IP 归属地查询被限流？**
A: 归属地结果会缓存 1 天。也可以设置 `export IPINFO_TOKEN=你的token` 使用 ipinfo.io 的免费 token。

## 📄 License

[MIT](LICENSE)
