#!/bin/bash
# ============================================================
# OpenResty Alpine容器配置调试脚本
# 使用docker运行OpenResty容器，并挂载waf模块和配置文件，方便开发和测试配置正确性
# ============================================================

set -e

echo "cleaning up old container..."
docker rm -f opdev 2>/dev/null || true

echo "Start the OpenResty development container with mounted volumes..."
# Start the OpenResty development container with mounted volumes
#   -v $(pwd)/nginx.conf:/usr/local/openresty/nginx/conf/nginx.conf \
docker run -itd --name opdev \
  -p 80:80 \
  -v $(pwd)/waf:/usr/local/openresty/lualib/waf \
  -v $(pwd)/nginx.vh.default.conf:/etc/nginx/conf.d/default.conf \
  -v $(pwd)/html:/usr/local/openresty/nginx/html \
  -e APK_MIRROR="mirrors.ustc.edu.cn" \
  tekintian/openresty:1.29.2.3-alpine

# 进入容器并切换到/usr/local/openresty/lualib/waf目录
# docker exec -it opdev /bin/bash

echo "OpenResty测试OK后即可执行构建物的推送:"
echo "./push.sh tekintian/openresty:1.29.2.3-alpine"
