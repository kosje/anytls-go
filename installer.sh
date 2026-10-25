#!/bin/bash

# ==========================================
# Anytls-go & Realm 综合管理脚本 (带 SNI 伪装与自毁卸载)
# ==========================================

# 颜色设置
RED="\033[31m"
GREEN="\033[32m"
YELLOW="\033[33m"
PLAIN="\033[0m"

# Anytls-go 变量
INSTALL_DIR="/root/anytls"
SERVICE_FILE="/etc/systemd/system/anytls.service"

# Realm 变量
REALM_BIN="/usr/local/bin/realm"
REALM_CONF_DIR="/etc/realm"
REALM_SERVICE="/etc/systemd/system/realm.service"

# 检查是否为root用户
if [ $EUID -ne 0 ]; then
    echo -e "${RED}❌ 错误：请使用 root 权限或 sudo 运行此脚本！${PLAIN}"
    exit 1
fi

# ==========================================
# 生成快捷命令 anytls
# ==========================================
if [ -f "$0" ] && [ "$(realpath $0)" != "/usr/local/bin/anytls" ]; then
    cp "$(realpath $0)" /usr/local/bin/anytls
    chmod +x /usr/local/bin/anytls
    echo -e "${GREEN}==========================================${PLAIN}"
    echo -e "${GREEN}✅ 快捷命令配置成功！${PLAIN}"
    echo -e "${GREEN}👉 以后在任意路径下输入 ${YELLOW}anytls${GREEN} 即可调出本面板${PLAIN}"
    echo -e "${GREEN}==========================================${PLAIN}"
    sleep 2
fi

# 安装依赖
install_dependencies() {
    echo -e "${YELLOW}正在检查并安装必要的依赖 (curl, wget, unzip, tar)...${PLAIN}"
    if command -v apt >/dev/null 2>&1; then
        apt update -y </dev/null && apt install -y curl wget unzip tar </dev/null
    elif command -v yum >/dev/null 2>&1; then
        yum install -y curl wget unzip tar </dev/null
    else
        echo -e "${RED}不支持的包管理器，请手动安装 curl, wget, unzip, tar！${PLAIN}"
    fi
}

# ==========================================
# Anytls-go 功能模块
# ==========================================

get_latest_version() {
    LATEST_VERSION=$(curl -s https://api.github.com/repos/anytls/anytls-go/releases/latest | grep '"tag_name":' | sed -E 's/.*"([^"]+)".*/\1/')
    if [ -z "$LATEST_VERSION" ]; then
        echo -e "${RED}获取最新版本失败，请检查网络！${PLAIN}"
        exit 1
    fi
    VERSION_NUM=${LATEST_VERSION#v}
    echo -e "${GREEN}检测到 Anytls-go 最新版本为: ${LATEST_VERSION}${PLAIN}"
}


# IP 检测模块
detect_ip() {
    echo -e "${YELLOW}正在检测本机网络与公网 IP 地址...${PLAIN}"
    # IPv4 检测
    IPV4=$(curl -s4m 4 https://api.ipify.org || curl -s4m 4 https://ifconfig.me || curl -s4m 4 https://icanhazip.com || curl -s4m 4 https://ip.sb)
    # IPv6 检测
    IPV6=$(curl -s6m 4 https://api64.ipify.org || curl -s6m 4 https://ifconfig.me || curl -s6m 4 https://icanhazip.com || curl -s6m 4 https://ip.sb)

    # 简单格式校验
    if [[ ! "$IPV4" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]]; then
        IPV4=""
    fi
    if [[ ! "$IPV6" =~ : ]]; then
        IPV6=""
    fi

    if [ -n "$IPV4" ] && [ -n "$IPV6" ]; then
        NET_TYPE="IPv4 / IPv6 双栈"
        LISTEN_ADDR=":${PORT}"
    elif [ -n "$IPV4" ]; then
        NET_TYPE="IPv4 单栈"
        LISTEN_ADDR="0.0.0.0:${PORT}"
    elif [ -n "$IPV6" ]; then
        NET_TYPE="IPv6 单栈"
        LISTEN_ADDR="[::]:${PORT}"
    else
        NET_TYPE="未知网络 (默认 IPv4 兜底)"
        IPV4="127.0.0.1"
        LISTEN_ADDR="0.0.0.0:${PORT}"
    fi
}

# 输出 Anytls 节点协议与分享链接
output_anytls_links() {
    HOST_NAME=$(hostname)
    BASE_PARAM="security=tls${LINK_SNI}&insecure=1&allowInsecure=1&type=tcp&headerType=none"

    echo -e "${GREEN}========================================${PLAIN}"
    echo -e "${GREEN}✅ Anytls-go 节点配置与协议信息${PLAIN}"
    echo -e "${GREEN}========================================${PLAIN}"
    echo -e "👉 网络环境: ${YELLOW}${NET_TYPE}${PLAIN}"
    if [ -n "$IPV4" ]; then
        echo -e "👉 IPv4 地址: ${YELLOW}${IPV4}${PLAIN}"
    fi
    if [ -n "$IPV6" ]; then
        echo -e "👉 IPv6 地址: ${YELLOW}${IPV6}${PLAIN}"
    fi
    echo -e "👉 监听地址: ${YELLOW}${LISTEN_ADDR}${PLAIN}"
    echo -e "👉 连接端口: ${YELLOW}${PORT}${PLAIN}"
    echo -e "👉 连接密码: ${YELLOW}${PASSWORD}${PLAIN}"
    if [ -n "$DOMAIN" ]; then
        echo -e "👉 伪装域名: ${YELLOW}${DOMAIN} (作为 SNI 伪装)${PLAIN}"
    fi
    echo -e "${GREEN}----------------------------------------${PLAIN}"

    if [ -n "$IPV4" ] && [ -n "$IPV6" ]; then
        # 双栈环境：同时输出 IPv4 和 IPv6 两个协议链接
        ANYTLS_LINK_V4="anytls://${PASSWORD}@${IPV4}:${PORT}?${BASE_PARAM}#${HOST_NAME}-IPv4"
        ANYTLS_LINK_V6="anytls://${PASSWORD}@[${IPV6}]:${PORT}?${BASE_PARAM}#${HOST_NAME}-IPv6"

        echo -e "🔗 ${GREEN}检测到双栈网络，已输出双栈协议链接 (支持 IPv4 / IPv6 分别连接):${PLAIN}\n"
        echo -e "🌐 ${GREEN}[IPv4 协议节点]:${PLAIN}"
        echo -e "${YELLOW}${ANYTLS_LINK_V4}${PLAIN}\n"
        echo -e "🌐 ${GREEN}[IPv6 协议节点]:${PLAIN}"
        echo -e "${YELLOW}${ANYTLS_LINK_V6}${PLAIN}"
        if [ -n "$DOMAIN" ]; then
            ANYTLS_LINK_DOMAIN="anytls://${PASSWORD}@${DOMAIN}:${PORT}?${BASE_PARAM}#${HOST_NAME}-Domain"
            echo -e "\n🌐 ${GREEN}[域名双栈节点 (需域名解析 A / AAAA 记录)]:${PLAIN}"
            echo -e "${YELLOW}${ANYTLS_LINK_DOMAIN}${PLAIN}"
        fi
    elif [ -n "$IPV6" ]; then
        # 仅有 IPv6 环境：输出 IPv6 协议
        ANYTLS_LINK_V6="anytls://${PASSWORD}@[${IPV6}]:${PORT}?${BASE_PARAM}#${HOST_NAME}-IPv6"
        echo -e "🔗 ${GREEN}检测到 IPv6 单栈网络，输出 IPv6 协议链接:${PLAIN}"
        echo -e "${YELLOW}${ANYTLS_LINK_V6}${PLAIN}"
        if [ -n "$DOMAIN" ]; then
            ANYTLS_LINK_DOMAIN="anytls://${PASSWORD}@${DOMAIN}:${PORT}?${BASE_PARAM}#${HOST_NAME}-Domain"
            echo -e "\n🌐 ${GREEN}[域名节点]:${PLAIN}"
            echo -e "${YELLOW}${ANYTLS_LINK_DOMAIN}${PLAIN}"
        fi
    else
        # 只有 IPv4 环境：只输出 IPv4 协议
        ANYTLS_LINK_V4="anytls://${PASSWORD}@${IPV4}:${PORT}?${BASE_PARAM}#${HOST_NAME}"
        echo -e "🔗 ${GREEN}检测到 IPv4 网络，输出 IPv4 协议链接:${PLAIN}"
        echo -e "${YELLOW}${ANYTLS_LINK_V4}${PLAIN}"
        if [ -n "$DOMAIN" ]; then
            ANYTLS_LINK_DOMAIN="anytls://${PASSWORD}@${DOMAIN}:${PORT}?${BASE_PARAM}#${HOST_NAME}-Domain"
            echo -e "\n🌐 ${GREEN}[域名节点]:${PLAIN}"
            echo -e "${YELLOW}${ANYTLS_LINK_DOMAIN}${PLAIN}"
        fi
    fi
    echo -e "${GREEN}========================================${PLAIN}"
    echo -e "服务状态检查: systemctl status anytls"
}

# 查看现有 Anytls-go 节点信息
show_anytls_info() {
    if [ ! -f "$SERVICE_FILE" ]; then
        echo -e "${RED}未检测到 Anytls-go 服务文件，请先安装！${PLAIN}"
        return 1
    fi

    LISTEN_LINE=$(grep -E 'ExecStart=.*anytls-server' "$SERVICE_FILE")
    PORT=$(echo "$LISTEN_LINE" | grep -oE ':[0-9]+' | tr -d ':' | head -n 1)
    PASSWORD=$(echo "$LISTEN_LINE" | sed -E 's/.*-p ([^ ]+).*/\1/')

    if [ -z "$PORT" ] || [ -z "$PASSWORD" ]; then
        echo -e "${RED}无法从服务配置文件中解析端口和密码！${PLAIN}"
        return 1
    fi

    detect_ip
    output_anytls_links
}

install_anytls() {
    if [ -d "$INSTALL_DIR" ]; then
        echo -e "${YELLOW}Anytls-go 似乎已经安装。${PLAIN}"
        read -p "是否查看现有节点协议链接? [y/n, 默认 y]: " VIEW_NOW </dev/tty
        if [[ "$VIEW_NOW" != "n" && "$VIEW_NOW" != "N" ]]; then
            show_anytls_info
            exit 0
        fi
        echo -e "${YELLOW}如果需要重新安装，请先选择卸载后再进行安装。${PLAIN}"
        exit 1
    fi

    install_dependencies
    
    PORT=$(shuf -i 10000-65000 -n 1)
    PASSWORD=$(tr -dc A-Za-z0-9 </dev/urandom | head -c 20)

    detect_ip

    echo -e "${GREEN}========================================${PLAIN}"
    echo -e "${YELLOW}是否配置自定义域名作为 SNI 流量伪装?${PLAIN}"
    echo -e "注：Anytls 核心原生不支持加载真实 CA 证书，客户端仍需开启跳过证书验证 (insecure)。"
    echo -e "但配置真实域名作为 SNI 有助于提升流量混淆的安全伪装效果。"
    read -p "请输入选项 [y/n，默认 n]: " USE_DOMAIN </dev/tty

    DOMAIN=""
    LINK_SNI=""

    if [[ "$USE_DOMAIN" == "y" || "$USE_DOMAIN" == "Y" ]]; then
        read -p "请输入您的域名 (如 example.com): " DOMAIN </dev/tty
        if [ -z "$DOMAIN" ]; then
            echo -e "${RED}域名不能为空！${PLAIN}"
            exit 1
        fi
        LINK_SNI="&sni=$DOMAIN"
    fi

    get_latest_version

    echo -e "${YELLOW}正在下载 Anytls-go ${LATEST_VERSION}...${PLAIN}"
    mkdir -p $INSTALL_DIR
    cd $INSTALL_DIR

    ARCH=$(uname -m)
    if [[ "$ARCH" == "aarch64" || "$ARCH" == "arm64" ]]; then
        ANYTLS_ARCH="arm64"
    else
        ANYTLS_ARCH="amd64"
    fi
    DOWNLOAD_URL="https://github.com/anytls/anytls-go/releases/download/${LATEST_VERSION}/anytls_${VERSION_NUM}_linux_${ANYTLS_ARCH}.zip"
    
    wget -N --no-check-certificate -O anytls.zip "$DOWNLOAD_URL"
    if [ $? -ne 0 ]; then
        echo -e "${RED}下载失败，请检查服务器网络！${PLAIN}"
        rm -rf $INSTALL_DIR
        exit 1
    fi

    unzip anytls.zip
    rm -f anytls.zip
    chmod +x anytls-server

    echo -e "${YELLOW}正在配置 Systemd 服务...${PLAIN}"
    cat > $SERVICE_FILE << EOT
[Unit]
Description=AnyTLS Server Service
After=network-online.target

[Service]
Type=simple
User=root
WorkingDirectory=${INSTALL_DIR}
ExecStart=${INSTALL_DIR}/anytls-server -l ${LISTEN_ADDR} -p ${PASSWORD}
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
EOT

    systemctl daemon-reload
    systemctl enable anytls
    systemctl start anytls

    output_anytls_links
}

update_anytls() {
    if [ ! -f "$SERVICE_FILE" ]; then
        echo -e "${RED}未检测到 Anytls-go，请先安装！${PLAIN}"
        exit 1
    fi

    get_latest_version
    echo -e "${YELLOW}正在停止现有服务...${PLAIN}"
    systemctl stop anytls

    echo -e "${YELLOW}正在下载新版本...${PLAIN}"
    cd $INSTALL_DIR

    ARCH=$(uname -m)
    if [[ "$ARCH" == "aarch64" || "$ARCH" == "arm64" ]]; then
        ANYTLS_ARCH="arm64"
    else
        ANYTLS_ARCH="amd64"
    fi
    DOWNLOAD_URL="https://github.com/anytls/anytls-go/releases/download/${LATEST_VERSION}/anytls_${VERSION_NUM}_linux_${ANYTLS_ARCH}.zip"
    wget -N --no-check-certificate -O anytls.zip "$DOWNLOAD_URL"
    
    if [ $? -ne 0 ]; then
        echo -e "${RED}下载失败！恢复之前的服务状态...${PLAIN}"
        systemctl start anytls
        exit 1
    fi

    rm -f anytls-server
    unzip anytls.zip
    rm -f anytls.zip
    chmod +x anytls-server

    echo -e "${YELLOW}正在启动服务...${PLAIN}"
    systemctl start anytls
    echo -e "${GREEN}✅ Anytls-go 已成功更新到最新版本 ${LATEST_VERSION}！${PLAIN}"
}

uninstall_anytls() {
    echo -e "${YELLOW}正在卸载 Anytls-go...${PLAIN}"
    pkill -f anytls-server 2>/dev/null
    if [ -f "$SERVICE_FILE" ]; then
        systemctl stop anytls
        systemctl disable anytls
        rm -f $SERVICE_FILE
        systemctl daemon-reload
    fi
    rm -rf $INSTALL_DIR
    echo -e "${GREEN}✅ Anytls-go 卸载完成！${PLAIN}"
}

# ==========================================
# Realm 中转功能模块
# ==========================================

install_realm() {
    echo -e "${GREEN}==========================================${PLAIN}"
    echo -e "${GREEN}    欢迎使用 Realm 一键中转部署脚本${PLAIN}"
    echo -e "${GREEN}==========================================${PLAIN}"

    install_dependencies

    read -p "请输入本地中转机监听端口 [默认 12345]: " LOCAL_PORT </dev/tty
    LOCAL_PORT=${LOCAL_PORT:-12345}

    read -p "请输入落地节点 IP [默认 127.0.0.1]: " REMOTE_IP </dev/tty
    REMOTE_IP=${REMOTE_IP:-127.0.0.1}

    read -p "请输入落地节点端口 [默认 12345]: " REMOTE_PORT </dev/tty
    REMOTE_PORT=${REMOTE_PORT:-12345}

    echo -e "\n${YELLOW}[1/4] 开始检测系统架构并下载 Realm (musl 静态编译版)...${PLAIN}"
    ARCH=$(uname -m)
    if [[ "$ARCH" == "x86_64" ]]; then
        REALM_URL="https://github.com/zhboner/realm/releases/latest/download/realm-x86_64-unknown-linux-musl.tar.gz"
    elif [[ "$ARCH" == "aarch64" || "$ARCH" == "arm64" ]]; then
        REALM_URL="https://github.com/zhboner/realm/releases/latest/download/realm-aarch64-unknown-linux-musl.tar.gz"
    elif [[ "$ARCH" == "armv7"* || "$ARCH" == "armhf" ]]; then
        REALM_URL="https://github.com/zhboner/realm/releases/latest/download/realm-armv7-unknown-linux-musleabihf.tar.gz"
    else
        echo -e "${RED}❌ 不支持的系统架构: $ARCH${PLAIN}"
        exit 1
    fi

    # 若已有服务正在运行先暂停，防止覆盖二进制报 Text file busy
    systemctl stop realm 2>/dev/null

    wget -N --no-check-certificate -qO realm.tar.gz "$REALM_URL" || curl -sL -k -o realm.tar.gz "$REALM_URL"
    if [ $? -ne 0 ] || [ ! -s realm.tar.gz ]; then
        echo -e "${RED}❌ 下载 Realm 失败，请检查中转机网络是否能正常访问 GitHub。${PLAIN}"
        rm -f realm.tar.gz
        exit 1
    fi

    tar -xf realm.tar.gz
    if [ ! -f realm ]; then
        echo -e "${RED}❌ 解压 Realm 失败！${PLAIN}"
        rm -f realm.tar.gz
        exit 1
    fi
    chmod +x realm
    mv -f realm $REALM_BIN
    rm -f realm.tar.gz

    echo -e "${YELLOW}[2/4] 生成配置文件...${PLAIN}"
    mkdir -p $REALM_CONF_DIR
    cat <<INICFG > ${REALM_CONF_DIR}/config.toml
[network]
no_tcp_delay = true
use_v6 = false

[[endpoints]]
listen = "0.0.0.0:${LOCAL_PORT}"
remote = "${REMOTE_IP}:${REMOTE_PORT}"
INICFG

    echo -e "${YELLOW}[3/4] 配置 Systemd 守护进程...${PLAIN}"
    cat <<SVC > $REALM_SERVICE
[Unit]
Description=realm
After=network-online.target
Wants=network-online.target systemd-networkd-wait-online.service

[Service]
Type=simple
User=root
Restart=on-failure
RestartSec=5s
LimitNOFILE=1048576
ExecStart=${REALM_BIN} -c ${REALM_CONF_DIR}/config.toml

[Install]
WantedBy=multi-user.target
SVC

    echo -e "${YELLOW}[4/4] 启动 Realm 服务...${PLAIN}"
    systemctl daemon-reload
    systemctl enable --now realm

    if systemctl is-active --quiet realm; then
        echo -e "${GREEN}==========================================${PLAIN}"
        echo -e "${GREEN}✅ Realm 中转服务搭建成功并已启动！${PLAIN}"
        echo -e "👉 中转机监听端口: ${YELLOW}${LOCAL_PORT}${PLAIN}"
        echo -e "👉 目标落地节点: ${YELLOW}${REMOTE_IP}:${REMOTE_PORT}${PLAIN}"
        echo -e "${GREEN}------------------------------------------${PLAIN}"
        echo -e "${YELLOW}⚠️ 最后提醒: 请务必确保当前中转机${PLAIN}"
        echo -e "${YELLOW}的系统防火墙/服务商安全组已放行 TCP 端口 ${LOCAL_PORT}${PLAIN}"
        echo -e "${GREEN}==========================================${PLAIN}"
    else
        echo -e "${RED}❌ 服务启动失败，请运行 'systemctl status realm' 查看错误日志。${PLAIN}"
    fi
}

uninstall_realm() {
    echo -e "${YELLOW}正在卸载 Realm 中转服务...${PLAIN}"
    if [ -f "$REALM_SERVICE" ]; then
        systemctl stop realm
        systemctl disable realm
        rm -f $REALM_SERVICE
        systemctl daemon-reload
    fi
    rm -rf $REALM_CONF_DIR
    rm -f $REALM_BIN
    echo -e "${GREEN}✅ Realm 中转服务卸载完成！${PLAIN}"
}

# ==========================================
# 卸载脚本与快捷命令模块
# ==========================================
uninstall_script() {
    echo -e "${YELLOW}警告：此操作将彻底删除本管理脚本及快捷命令 'anytls'。${PLAIN}"
    read -p "是否需要同时卸载已运行的 AnyTLS 和 Realm 服务？(y/n, 默认 n): " rm_srv </dev/tty
    if [[ "$rm_srv" == "y" || "$rm_srv" == "Y" ]]; then
        uninstall_anytls
        uninstall_realm
    fi
    
    echo -e "${YELLOW}正在清理脚本文件...${PLAIN}"
    rm -f /usr/local/bin/anytls
    
    # 获取真实执行路径并自毁
    SCRIPT_PATH=$(realpath "$0")
    rm -f "$SCRIPT_PATH"
    
    echo -e "${GREEN}✅ 脚本及快捷命令已完全卸载！您以后将无法使用 anytls 唤出面板。${PLAIN}"
    exit 0
}

# ==========================================
# 主菜单逻辑
# ==========================================
echo -e "${GREEN}Anytls-go & Realm 综合管理脚本${PLAIN}"
echo -e "=========================================="
echo -e " 1. ${GREEN}安装${PLAIN} Anytls-go 节点"
echo -e " 2. ${GREEN}查看${PLAIN} Anytls-go 节点协议信息"
echo -e " 3. ${GREEN}更新${PLAIN} Anytls-go 节点"
echo -e " 4. ${RED}卸载${PLAIN} Anytls-go 节点"
echo -e "------------------------------------------"
echo -e " 5. ${GREEN}安装/配置${PLAIN} Realm 极简中转"
echo -e " 6. ${RED}卸载${PLAIN} Realm 中转"
echo -e "------------------------------------------"
echo -e " 7. ${RED}完全卸载${PLAIN} 本管理脚本及快捷命令"
echo -e "=========================================="
echo -e " 0. 退出脚本"
echo -e "=========================================="
read -p "请输入选项 [0-7]: " num </dev/tty

case "$num" in
    1) install_anytls ;;
    2) show_anytls_info ;;
    3) update_anytls ;;
    4)
        read -p "确定要卸载 Anytls-go 吗？(y/n): " confirm </dev/tty
        if [[ "$confirm" == "y" || "$confirm" == "Y" ]]; then uninstall_anytls; fi
        ;;
    5) install_realm ;;
    6)
        read -p "确定要卸载 Realm 中转吗？(y/n): " confirm </dev/tty
        if [[ "$confirm" == "y" || "$confirm" == "Y" ]]; then uninstall_realm; fi
        ;;
    7)
        read -p "确定要彻底删除本脚本和快捷命令吗？(y/n): " confirm </dev/tty
        if [[ "$confirm" == "y" || "$confirm" == "Y" ]]; then uninstall_script; fi
        ;;
    0) exit 0 ;;
    *) echo -e "${RED}输入错误，请重新运行脚本！${PLAIN}" ;;
esac
