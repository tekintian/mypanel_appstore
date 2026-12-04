#!/bin/sh
# @author tekintian <tekintian@gmail.com>
# @see https://ai.tekin.cn
#
# 说明：nginx.conf 不含 ${VAR} 占位符，且与镜像内 build/nginx.conf 完全一致，
# 因此不再做 envsubst 原地改写（原地改写会误伤 $remote_addr 等 nginx 变量）。

set -eo pipefail

NGINX_CONF="/usr/local/openresty/nginx/conf/nginx.conf"
SSL_DIR="/usr/local/openresty/nginx/conf/ssl"

echo "========================================="
echo "OpenResty 启动初始化"
echo "========================================="

# ---- 动态处理 APK 镜像源 ----
if [ -n "${APK_MIRROR:-}" ]; then
    echo "🔧 检测到 APK_MIRROR，正在替换软件源域名为: ${APK_MIRROR}"
    sed -i "s|\(https\?://\)[^/]*|\1${APK_MIRROR}|g" /etc/apk/repositories
fi

# ---- 运行目录 ----
# nginx 临时目录声明在 nginx.conf 中，容器重启后 /var/run 会被清空，需每次创建
mkdir -p /var/run/openresty/nginx-client-body \
         /var/run/openresty/nginx-proxy \
         /var/run/openresty/nginx-fastcgi \
         /var/run/openresty/nginx-uwsgi \
         /var/run/openresty/nginx-scgi

# ---- 默认站点证书兜底 ----
# 面板安装时会用 MyPanel CA 为 localhost 签发证书；若 CA 尚未创建，
# 默认站点(conf/default/00.default.conf)的 443 ssl 监听会因缺少证书导致
# nginx 启动失败，这里生成一张自签名证书兜底，面板签发后会自动覆盖。
if [ ! -f "${SSL_DIR}/fullchain.pem" ] || [ ! -f "${SSL_DIR}/privkey.pem" ]; then
    echo "⚠️  未检测到默认站点证书，生成自签名证书兜底..."
    mkdir -p "${SSL_DIR}"
    if openssl req -x509 -nodes -newkey rsa:2048 -days 3650 \
        -keyout "${SSL_DIR}/privkey.pem" \
        -out "${SSL_DIR}/fullchain.pem" \
        -subj "/C=CN/O=MyPanel/CN=localhost" >/dev/null 2>&1; then
        echo "✅ 自签名证书已生成"
    else
        echo "⚠️  自签名证书生成失败"
    fi
fi

# ---- Nginx 配置校验 ----
echo "🔍 校验 Nginx 配置..."
openresty -t 2>&1 | sed 's/^/  /'
echo "✅ 配置校验通过"

echo "========================================="
echo "🚀 启动 OpenResty..."
echo "========================================="

exec "$@"
