#!/bin/bash

# OpenResty 模块配置测试脚本
# 使用方法: ./test_openresty_modules.sh

set -e

echo "========================================="
echo "  OpenResty 模块配置测试"
echo "========================================="
echo ""

# 配置
API_URL="http://localhost:8080/api/v2"
WEBSITE_ID=1

# 颜色定义
GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# 测试函数
test_step() {
    echo -e "${YELLOW}>>> $1${NC}"
}

success() {
    echo -e "${GREEN}✓ $1${NC}"
}

error() {
    echo -e "${RED}✗ $1${NC}"
    exit 1
}

# 测试 1: 获取当前配置
test_step "测试 1: 获取当前模块配置"
RESPONSE=$(curl -s "${API_URL}/openresty/modules/config?websiteId=${WEBSITE_ID}")
if echo "$RESPONSE" | grep -q "code"; then
    success "成功获取配置"
    echo "$RESPONSE" | jq .
else
    error "获取配置失败: $RESPONSE"
fi
echo ""

# 测试 2: 启用 Brotli
test_step "测试 2: 启用 Brotli 压缩"
RESPONSE=$(curl -s -X POST "${API_URL}/openresty/modules/config" \
    -H "Content-Type: application/json" \
    -d "{
        \"websiteId\": ${WEBSITE_ID},
        \"brotli\": true,
        \"brotliLevel\": 6,
        \"geoip2\": false,
        \"subsFilter\": false,
        \"webdav\": false,
        \"rtmp\": false
    }")

if echo "$RESPONSE" | grep -q "code.*200\|success"; then
    success "Brotli 配置更新成功"
else
    error "Brotli 配置更新失败: $RESPONSE"
fi
echo ""

# 测试 3: 检查配置文件是否生成
test_step "测试 3: 检查配置文件"
CONFIG_FILE="/www/sites/${WEBSITE_ID}/nginx/modules.conf"
if [ -f "$CONFIG_FILE" ]; then
    success "配置文件已生成: $CONFIG_FILE"
    echo ""
    echo "配置文件内容:"
    echo "----------------------------------------"
    cat "$CONFIG_FILE"
    echo "----------------------------------------"
else
    error "配置文件不存在: $CONFIG_FILE"
fi
echo ""

# 测试 4: 检查 OpenResty 日志
test_step "测试 4: 检查 OpenResty 重载日志"
if command -v docker &> /dev/null; then
    LOGS=$(docker logs mypanel-core 2>&1 | grep "OpenResty" | tail -5)
    if [ -n "$LOGS" ]; then
        success "找到 OpenResty 相关日志:"
        echo "$LOGS"
    else
        echo -e "${YELLOW}⚠ 未找到 OpenResty 日志${NC}"
    fi
else
    echo -e "${YELLOW}⚠ Docker 未安装，跳过日志检查${NC}"
fi
echo ""

# 测试 5: 验证 Brotli 是否工作
test_step "测试 5: 测试 Brotli 压缩（需要域名）"
echo -e "${YELLOW}请手动测试:${NC}"
echo "curl -H 'Accept-Encoding: br' -I http://your-domain.com/test.html"
echo ""
echo "期望看到: Content-Encoding: br"
echo ""

# 测试 6: 测试其他模块
test_step "测试 6: 启用所有模块"
RESPONSE=$(curl -s -X POST "${API_URL}/openresty/modules/config" \
    -H "Content-Type: application/json" \
    -d "{
        \"websiteId\": ${WEBSITE_ID},
        \"brotli\": true,
        \"brotliLevel\": 8,
        \"geoip2\": true,
        \"subsFilter\": true,
        \"webdav\": true,
        \"rtmp\": true
    }")

if echo "$RESPONSE" | grep -q "code.*200\|success"; then
    success "所有模块配置更新成功"
    echo ""
    echo "更新后的配置:"
    cat "$CONFIG_FILE"
else
    error "配置更新失败: $RESPONSE"
fi
echo ""

# 总结
echo "========================================="
echo "  测试完成"
echo "========================================="
echo ""
echo "下一步:"
echo "1. 确保在网站配置中包含 modules.conf"
echo "   include /www/sites/${WEBSITE_ID}/nginx/modules.conf;"
echo ""
echo "2. 检查 OpenResty 状态"
echo "   docker exec openresty openresty -t"
echo ""
echo "3. 查看完整文档"
echo "   docs/archive/OPENRESTY_MODULE_INTEGRATION_GUIDE.md"
echo ""
