#!/bin/bash

# ==========================================
# AnyTLS-go 一键安装与管理脚本 (支持 Jetpac eSIM 免流 SNI)
# 协议: AnyTLS (anytls/anytls-go)
# ==========================================

export LANG=en_US.UTF-8

RED="\033[1;91m"
GREEN="\033[1;32m"
YELLOW="\033[1;33m"
PURPLE="\033[1;35m"
SKYBLUE="\033[1;36m"
PLAIN="\033[0m"

INSTALL_DIR="/etc/anytls"
BIN_FILE="${INSTALL_DIR}/anytls-server"
CONF_FILE="${INSTALL_DIR}/config.env"
URL_FILE="${INSTALL_DIR}/url.txt"
SERVICE_FILE="/etc/systemd/system/anytls.service"
OPENRC_FILE="/etc/init.d/anytls"

[[ $EUID -ne 0 ]] && echo -e "${RED}错误：请使用 root 权限运行此脚本！${PLAIN}" && exit 1

command_exists() {
    command -v "$1" >/dev/null 2>&1
}

install_dependencies() {
    local deps=("curl" "wget" "unzip" "tar")
    local missing=()
    for dep in "${deps[@]}"; do
        command_exists "$dep" || missing+=("$dep")
    done

    if [ ${#missing[@]} -gt 0 ]; then
        echo -e "${YELLOW}正在安装依赖: ${missing[*]} ...${PLAIN}"
        if command_exists apt; then
            apt update -y >/dev/null 2>&1 && DEBIAN_FRONTEND=noninteractive apt install -y "${missing[@]}" >/dev/null 2>&1
        elif command_exists dnf; then
            dnf install -y "${missing[@]}" >/dev/null 2>&1
        elif command_exists yum; then
            yum install -y "${missing[@]}" >/dev/null 2>&1
        elif command_exists apk; then
            apk add --no-cache "${missing[@]}" >/dev/null 2>&1
        else
            echo -e "${RED}不支持的包管理器，请手动安装: ${missing[*]}${PLAIN}"
            exit 1
        fi
    fi

    if ! command_exists qrencode; then
        echo -e "${YELLOW}正在安装二维码工具 qrencode ...${PLAIN}"
        if command_exists apt; then
            apt update -y >/dev/null 2>&1 && DEBIAN_FRONTEND=noninteractive apt install -y qrencode >/dev/null 2>&1 || true
        elif command_exists dnf; then
            dnf install -y qrencode >/dev/null 2>&1 || true
        elif command_exists yum; then
            yum install -y qrencode >/dev/null 2>&1 || true
        elif command_exists apk; then
            apk add --no-cache libqrencode-tools >/dev/null 2>&1 || true
        fi
    fi
}

detect_ip() {
    IPV4=$(curl -s4m 4 https://api.ipify.org || curl -s4m 4 https://ipv4.ip.sb || curl -s4m 4 https://ifconfig.me)
    IPV6=$(curl -s6m 4 https://api64.ipify.org || curl -s6m 4 https://ipv6.ip.sb)

    [[ ! "$IPV4" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] && IPV4=""
    [[ ! "$IPV6" =~ : ]] && IPV6=""

    if [ -n "$IPV4" ] && [ -n "$IPV6" ]; then
        NET_TYPE="IPv4 / IPv6 双栈"
    elif [ -n "$IPV4" ]; then
        NET_TYPE="IPv4 单栈"
    elif [ -n "$IPV6" ]; then
        NET_TYPE="IPv6 单栈"
    else
        NET_TYPE="未知网络"
    fi
}

allow_port() {
    local port=$1
    if command_exists ufw && ufw status 2>/dev/null | grep -q "Status: active"; then
        ufw allow "${port}/tcp" >/dev/null 2>&1
    fi
    if command_exists firewall-cmd && systemctl is-active --quiet firewalld; then
        firewall-cmd --permanent --add-port="${port}/tcp" >/dev/null 2>&1
        firewall-cmd --reload >/dev/null 2>&1
    fi
}

select_sni() {
    echo -e "${GREEN}请选择 SNI 伪装域名 (含 Jetpac eSIM 免流预设):${PLAIN}"
    echo "  1. maps.google.com  (Jetpac 默认)"
    echo "  2. api.whatsapp.com (Jetpac 免流)"
    echo "  3. grab.com         (Jetpac 免流)"
    echo "  4. wa.me            (Jetpac 免流)"
    echo "  5. 自定义 SNI 域名"
    echo -e "${SKYBLUE}--------------------------------${PLAIN}"
    read -p "$(echo -e "${YELLOW}请输入选择 (直接回车默认 1): ${PLAIN}")" sni_choice </dev/tty

    case "$sni_choice" in
        2) SNI_DOMAIN="api.whatsapp.com" ;;
        3) SNI_DOMAIN="grab.com" ;;
        4) SNI_DOMAIN="wa.me" ;;
        5)
            read -p "$(echo -e "${YELLOW}请输入自定义 SNI 域名 (如 bing.com): ${PLAIN}")" custom_sni </dev/tty
            SNI_DOMAIN="${custom_sni:-maps.google.com}"
            ;;
        *|1) SNI_DOMAIN="maps.google.com" ;;
    esac
    echo -e "${GREEN}已选择 SNI 域名: ${PURPLE}${SNI_DOMAIN}${PLAIN}"
}

setup_service() {
    if command_exists rc-service; then
        cat > "$OPENRC_FILE" <<EOF
#!/sbin/openrc-run

name="anytls"
description="AnyTLS Server Service"
command="${BIN_FILE}"
command_args="-l :${PORT} -p ${PASSWORD}"
command_background="yes"
pidfile="/run/anytls.pid"

depend() {
    need net
}
EOF
        chmod +x "$OPENRC_FILE"
        rc-update add anytls default >/dev/null 2>&1
        rc-service anytls restart
    elif command_exists systemctl; then
        cat > "$SERVICE_FILE" <<EOF
[Unit]
Description=AnyTLS Server Service
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=root
WorkingDirectory=${INSTALL_DIR}
ExecStart=${BIN_FILE} -l :${PORT} -p ${PASSWORD}
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF
        systemctl daemon-reload
        systemctl enable anytls >/dev/null 2>&1
        systemctl restart anytls
    else
        echo -e "${RED}未检测到 systemctl 或 rc-service，无法配置系统服务！${PLAIN}"
        exit 1
    fi
}

print_qr() {
    local link="$1"
    if command_exists qrencode; then
        echo -e "${SKYBLUE}[二维码 (小火箭/客户端扫码导入)]:${PLAIN}"
        qrencode -t ANSIUTF8 "$link"
        echo ""
    else
        echo -e "${YELLOW}提示：未检测到 qrencode，跳过二维码显示（不影响节点链接使用）。${PLAIN}\n"
    fi
}

generate_links() {
    detect_ip
    local host_name
    host_name=$(hostname | tr ' ' '_')
    local query="security=tls&sni=${SNI_DOMAIN}&insecure=1&allowInsecure=1&type=tcp&headerType=none"
    : > "$URL_FILE"

    echo ""
    echo -e "${GREEN}========================================${PLAIN}"
    echo -e "${GREEN}✅ AnyTLS 节点信息${PLAIN}"
    echo -e "${GREEN}========================================${PLAIN}"
    echo -e "网络环境: ${YELLOW}${NET_TYPE}${PLAIN}"
    echo -e "监听端口: ${YELLOW}${PORT}${PLAIN}"
    echo -e "连接密码: ${YELLOW}${PASSWORD}${PLAIN}"
    echo -e "SNI 域名: ${YELLOW}${SNI_DOMAIN}${PLAIN}"
    echo -e "${GREEN}----------------------------------------${PLAIN}"

    if [ -n "$IPV4" ]; then
        local link_v4="anytls://${PASSWORD}@${IPV4}:${PORT}?${query}#${host_name}-AnyTLS-v4"
        echo "$link_v4" >> "$URL_FILE"
        echo -e "${SKYBLUE}[IPv4 节点链接]:${PLAIN}"
        echo -e "${PURPLE}${link_v4}${PLAIN}\n"
        print_qr "$link_v4"
    fi

    if [ -n "$IPV6" ]; then
        local link_v6="anytls://${PASSWORD}@[${IPV6}]:${PORT}?${query}#${host_name}-AnyTLS-v6"
        echo "$link_v6" >> "$URL_FILE"
        echo -e "${SKYBLUE}[IPv6 节点链接]:${PLAIN}"
        echo -e "${PURPLE}${link_v6}${PLAIN}\n"
        print_qr "$link_v6"
    fi

    if [ -z "$IPV4" ] && [ -z "$IPV6" ]; then
        local link_local="anytls://${PASSWORD}@127.0.0.1:${PORT}?${query}#${host_name}-AnyTLS"
        echo "$link_local" >> "$URL_FILE"
        echo -e "${YELLOW}未能自动获取公网 IP，请手动替换链接中的 IP 地址:${PLAIN}"
        echo -e "${PURPLE}${link_local}${PLAIN}\n"
        print_qr "$link_local"
    fi

    echo -e "${GREEN}========================================${PLAIN}"
    echo -e "链接已保存至: ${YELLOW}${URL_FILE}${PLAIN}"
}

install_anytls() {
    install_dependencies

    echo -e "${GREEN}=== 开始安装 AnyTLS-go ===${PLAIN}"
    read -p "$(echo -e "${YELLOW}请输入监听端口 [1-65535] (直接回车随机生成): ${PLAIN}")" PORT </dev/tty
    if [ -z "$PORT" ]; then
        PORT=$(shuf -i 10000-65000 -n 1)
    elif [[ ! "$PORT" =~ ^[0-9]+$ ]] || [ "$PORT" -lt 1 ] || [ "$PORT" -gt 65535 ]; then
        echo -e "${RED}端口无效！${PLAIN}"
        exit 1
    fi

    read -p "$(echo -e "${YELLOW}请输入连接密码 (直接回车随机生成): ${PLAIN}")" PASSWORD </dev/tty
    if [ -z "$PASSWORD" ]; then
        PASSWORD=$(tr -dc 'A-Za-z0-9' </dev/urandom | head -c 16)
    fi

    select_sni

    echo -e "${YELLOW}正在获取 AnyTLS-go 最新版本...${PLAIN}"
    local latest_ver
    latest_ver=$(curl -fsSL https://api.github.com/repos/anytls/anytls-go/releases/latest | grep '"tag_name":' | sed -E 's/.*"([^"]+)".*/\1/')
    if [ -z "$latest_ver" ]; then
        echo -e "${RED}获取最新版本失败，请检查网络连接！${PLAIN}"
        exit 1
    fi
    local ver_num=${latest_ver#v}

    local arch anytls_arch
    arch=$(uname -m)
    case "$arch" in
        x86_64|amd64) anytls_arch="amd64" ;;
        aarch64|arm64) anytls_arch="arm64" ;;
        *)
            echo -e "${RED}暂不支持的架构: ${arch}${PLAIN}"
            exit 1
            ;;
    esac

    local download_url="https://github.com/anytls/anytls-go/releases/download/${latest_ver}/anytls_${ver_num}_linux_${anytls_arch}.zip"
    mkdir -p "$INSTALL_DIR"
    cd "$INSTALL_DIR" || exit 1

    echo -e "${YELLOW}正在下载 ${latest_ver} (${anytls_arch})...${PLAIN}"
    if ! wget -qO anytls.zip "$download_url"; then
        echo -e "${RED}下载失败: ${download_url}${PLAIN}"
        exit 1
    fi

    unzip -oq anytls.zip && rm -f anytls.zip
    chmod +x "$BIN_FILE"

    cat > "$CONF_FILE" <<EOF
PORT=${PORT}
PASSWORD=${PASSWORD}
SNI_DOMAIN=${SNI_DOMAIN}
EOF

    allow_port "$PORT"
    setup_service
    generate_links
}

change_sni() {
    if [ ! -f "$CONF_FILE" ]; then
        echo -e "${RED}未检测到已安装的 AnyTLS 配置，请先安装！${PLAIN}"
        return 1
    fi
    source "$CONF_FILE"
    select_sni
    cat > "$CONF_FILE" <<EOF
PORT=${PORT}
PASSWORD=${PASSWORD}
SNI_DOMAIN=${SNI_DOMAIN}
EOF
    generate_links
}

show_info() {
    if [ ! -f "$CONF_FILE" ]; then
        echo -e "${RED}未检测到已安装的 AnyTLS 配置，请先安装！${PLAIN}"
        return 1
    fi
    source "$CONF_FILE"
    generate_links
}

uninstall_anytls() {
    if command_exists rc-service; then
        rc-service anytls stop >/dev/null 2>&1
        rc-update del anytls default >/dev/null 2>&1
        rm -f "$OPENRC_FILE"
    elif command_exists systemctl; then
        systemctl stop anytls >/dev/null 2>&1
        systemctl disable anytls >/dev/null 2>&1
        rm -f "$SERVICE_FILE"
        systemctl daemon-reload
    fi
    rm -rf "$INSTALL_DIR"
    echo -e "${GREEN}AnyTLS 已彻底卸载！${PLAIN}"
}

menu() {
    clear
    echo -e "${SKYBLUE}========================================${PLAIN}"
    echo -e "${GREEN}     AnyTLS-go 一键部署与管理脚本${PLAIN}"
    echo -e "${SKYBLUE}========================================${PLAIN}"
    echo -e "  1. 安装 AnyTLS 节点"
    echo -e "  2. 切换 SNI 伪装域名 (Jetpac 免流预设)"
    echo -e "  3. 查看当前节点链接"
    echo -e "  4. 重启 AnyTLS 服务"
    echo -e "  5. 卸载 AnyTLS"
    echo -e "  0. 退出脚本"
    echo -e "${SKYBLUE}----------------------------------------${PLAIN}"
    read -p "$(echo -e "${YELLOW}请输入选项 [0-5]: ${PLAIN}")" choice </dev/tty

    case "$choice" in
        1) install_anytls ;;
        2) change_sni ;;
        3) show_info ;;
        4)
            if command_exists rc-service; then
                rc-service anytls restart
            else
                systemctl restart anytls
            fi
            echo -e "${GREEN}AnyTLS 服务已重启${PLAIN}"
            ;;
        5) uninstall_anytls ;;
        0) exit 0 ;;
        *) echo -e "${RED}无效选项！${PLAIN}" ;;
    esac
}

if [ "$1" == "install" ]; then
    install_anytls
elif [ "$1" == "sni" ]; then
    change_sni
elif [ "$1" == "info" ]; then
    show_info
elif [ "$1" == "uninstall" ]; then
    uninstall_anytls
else
    menu
fi
