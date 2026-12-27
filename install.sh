#!/bin/sh
#
#  cs-exit-check 一键安装脚本（POSIX sh，兼容 bash/dash/ash/busybox）
#
#  安装: curl -fsSL https://raw.githubusercontent.com/sdhahale/cs-exit-check/main/install.sh | sh
#        wget -qO- https://raw.githubusercontent.com/sdhahale/cs-exit-check/main/install.sh | sh
#  卸载: curl -fsSL https://raw.githubusercontent.com/sdhahale/cs-exit-check/main/install.sh | sh -s -- uninstall
#
#  可选环境变量:
#    CS_MIRROR  GitHub 加速前缀，如 CS_MIRROR=https://ghfast.top/
#    CS_LOCAL   从本地文件安装（离线/CI 测试用），如 CS_LOCAL=./cs.sh
#    CS_REPO    仓库，默认 sdhahale/cs-exit-check
#

REPO="${CS_REPO:-sdhahale/cs-exit-check}"
BRANCH="${CS_BRANCH:-main}"
MIRROR="${CS_MIRROR:-}"
RAW="${MIRROR}https://raw.githubusercontent.com/${REPO}/${BRANCH}"
NAME="cs"
MARKER="CS_EXIT_CHECK_MARKER"

if [ -t 1 ]; then
    R=$(printf '\033[31m'); G=$(printf '\033[32m'); Y=$(printf '\033[33m'); C=$(printf '\033[36m'); W=$(printf '\033[1m'); N=$(printf '\033[0m')
else
    R=""; G=""; Y=""; C=""; W=""; N=""
fi
info() { printf '%s\n' "${C}[信息]${N} $*"; }
ok()   { printf '%s\n' "${G}[完成]${N} $*"; }
warn() { printf '%s\n' "${Y}[警告]${N} $*" >&2; }
die()  { printf '%s\n' "${R}[错误]${N} $*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }

# ---------- 权限 ----------
SUDO=""
if [ "$(id -u)" -ne 0 ]; then
    if have sudo; then SUDO="sudo"; fi
fi
if [ "$(id -u)" -eq 0 ] || [ -n "$SUDO" ]; then
    BIN_DIR="/usr/local/bin"
else
    BIN_DIR="$HOME/.local/bin"
fi

# ---------- 包管理器 ----------
PM=""
for p in apt-get dnf yum apk pacman zypper opkg; do
    if have "$p"; then PM="$p"; break; fi
done

pkg_install() {
    [ $# -eq 0 ] && return 0
    if [ "$(id -u)" -ne 0 ] && [ -z "$SUDO" ]; then
        warn "非 root 且无 sudo，无法自动安装依赖: $*"
        return 1
    fi
    info "正在安装依赖: $* （包管理器: ${PM:-未知}）"
    case "$PM" in
        apt-get) $SUDO apt-get update -qq >/dev/null 2>&1
                 $SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "$@" >/dev/null ;;
        dnf)     $SUDO dnf install -y -q "$@" >/dev/null ;;
        yum)     $SUDO yum install -y -q "$@" >/dev/null ;;
        apk)     $SUDO apk add --no-cache -q "$@" >/dev/null ;;
        pacman)  $SUDO pacman -Sy --noconfirm --needed "$@" >/dev/null ;;
        zypper)  $SUDO zypper -n -q install "$@" >/dev/null ;;
        opkg)    $SUDO opkg update >/dev/null 2>&1; $SUDO opkg install "$@" >/dev/null ;;
        *)       warn "未识别的包管理器，请手动安装: $*"; return 1 ;;
    esac
}

install_deps() {
    pkgs=""
    have bash || pkgs="$pkgs bash"
    if ! have curl; then
        case "$PM" in
            opkg) pkgs="$pkgs curl ca-bundle" ;;
            *)    pkgs="$pkgs curl ca-certificates" ;;
        esac
    fi
    if ! have ip; then
        case "$PM" in
            dnf|yum) pkgs="$pkgs iproute" ;;
            opkg)    pkgs="$pkgs ip-full" ;;
            *)       pkgs="$pkgs iproute2" ;;
        esac
    fi
    if [ -n "$pkgs" ]; then
        # shellcheck disable=SC2086
        pkg_install $pkgs || warn "部分依赖安装失败，将继续尝试安装"
    fi
    have bash || die "缺少 bash，请手动安装后重试"
    have curl || die "缺少 curl，请手动安装后重试"
    have ip   || warn "未安装 iproute2（ip 命令），内核路由追踪功能将不可用"
}

fetch() { # url dest
    if have curl; then curl -fsSL --connect-timeout 10 --max-time 60 "$1" -o "$2"
    elif have wget; then wget -qO "$2" "$1"
    else return 1; fi
}

do_install() {
    printf '%s\n' "${W}====== cs-exit-check 安装程序 ======${N}"
    info "系统: $( (. /etc/os-release 2>/dev/null && printf '%s' "${PRETTY_NAME:-$NAME}") || uname -s) | $(uname -m) | 包管理器: ${PM:-未知}"
    install_deps

    tmp=$(mktemp 2>/dev/null || echo "/tmp/cs-install.$$")
    if [ -n "${CS_LOCAL:-}" ]; then
        [ -r "$CS_LOCAL" ] || die "找不到本地文件: $CS_LOCAL"
        info "从本地文件安装: $CS_LOCAL"
        cp "$CS_LOCAL" "$tmp" || die "复制失败"
    else
        info "下载: $RAW/cs.sh"
        if ! fetch "$RAW/cs.sh" "$tmp"; then
            rm -f "$tmp"
            die "下载失败。国内机器可使用加速: curl -fsSL ${RAW}/install.sh | CS_MIRROR=https://ghfast.top/ sh"
        fi
    fi
    if ! grep -q "$MARKER" "$tmp" || ! bash -n "$tmp" 2>/dev/null; then
        rm -f "$tmp"; die "脚本校验失败（下载内容不完整或被篡改）"
    fi

    dest="$BIN_DIR/$NAME"
    $SUDO mkdir -p "$BIN_DIR" || die "无法创建目录 $BIN_DIR"
    if [ -f "$dest" ] && ! grep -q "$MARKER" "$dest" 2>/dev/null; then
        bak="$dest.bak.$(date +%s)"
        warn "$dest 已存在且不是本工具，已备份为 $bak"
        $SUDO mv "$dest" "$bak" || die "备份失败"
    fi
    $SUDO cp "$tmp" "$dest" && $SUDO chmod 755 "$dest" || die "安装到 $dest 失败"
    rm -f "$tmp"

    ver=$(sed -n 's/^VERSION="\(.*\)"/\1/p' "$dest" | head -n1)
    ok "已安装 cs v${ver} -> $dest"

    case ":$PATH:" in
        *":$BIN_DIR:"*) ;;
        *) warn "$BIN_DIR 不在 PATH 中，请执行: echo 'export PATH=\"$BIN_DIR:\$PATH\"' >> ~/.profile && . ~/.profile" ;;
    esac

    cat <<EOF

${W}使用方法:${N}
  ${G}cs${N}                  打开交互菜单
  ${G}cs chatgpt.com${N}      检测单个网站的真实出口
  ${G}cs -c ai,stream${N}     按分类一键测试（stream/ai/social/bank/tech/game/cn）
  ${G}cs -a${N}               测试全部内置网站
  ${G}cs -h${N}               查看全部参数

EOF
}

do_uninstall() {
    removed=0
    for f in "/usr/local/bin/$NAME" "$HOME/.local/bin/$NAME"; do
        if [ -f "$f" ] && grep -q "$MARKER" "$f" 2>/dev/null; then
            if [ -w "$(dirname "$f")" ]; then rm -f "$f"; else $SUDO rm -f "$f"; fi && { ok "已删除 $f"; removed=1; }
        fi
    done
    rm -rf "${XDG_CACHE_HOME:-$HOME/.cache}/cs" 2>/dev/null
    [ "$removed" = 1 ] || warn "未找到已安装的 cs"
    [ -d "${XDG_CONFIG_HOME:-$HOME/.config}/cs" ] && info "自定义配置保留在 ${XDG_CONFIG_HOME:-$HOME/.config}/cs ，如不需要可手动删除"
}

case "${1:-install}" in
    install)   do_install ;;
    uninstall|remove) do_uninstall ;;
    *) die "未知参数: $1 （可用: install | uninstall）" ;;
esac
