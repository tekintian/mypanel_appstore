# envsubst v2.1.0智能环境变量替换

使用示例

## 🎯 优化后的入口脚本

```bash
#!/bin/sh
# @author tekintian <tekintian@gmail.com>
# @see https://ai.tekin.cn
# /usr/bin/envsubst
# 
set -eo pipefail

# ====================== 配置 ======================
NGINX_CONF="/usr/local/openresty/nginx/conf/nginx.conf"

echo "========================================="
echo "🔧 OpenResty 动态配置初始化"
echo "========================================="

# ====================== 变量替换逻辑（智能模式） ======================
if [ -f "$NGINX_CONF" ] && command -v envsubst >/dev/null 2>&1; then
    echo "🔄 正在应用环境变量到 nginx.conf..."
    
    # ✨ 智能模式：自动检测容器环境和挂载卷
    # - 容器内 + 挂载卷 → 自动使用安全模式（内容覆盖）
    # - 容器内 + 非挂载卷 → 自动使用标准模式（原子操作）
    # - 容器外 → 使用标准模式
    # - 容器内默认不备份，如需备份请使用 -i.bak
    
    if envsubst --keep-undefined --in-place "$NGINX_CONF" 2>/tmp/envsubst_stderr; then
        # 检查是否有智能检测提示
        if grep -q "Mounted volume detected" /tmp/envsubst_stderr 2>/dev/null; then
            echo "✅ 配置替换完成（自动安全模式）"
        else
            echo "✅ 配置替换完成"
        fi
        rm -f /tmp/envsubst_stderr
    else
        cat /tmp/envsubst_stderr 2>/dev/null || true
        rm -f /tmp/envsubst_stderr
        echo "⚠️  配置替换失败，使用原始配置"
    fi
else
    if [ ! -f "$NGINX_CONF" ]; then
        echo "⚠️  警告：未找到 $NGINX_CONF，跳过环境变量替换"
    else
        echo "⚠️  警告：envsubst 未安装，跳过环境变量替换"
    fi
fi

echo ""

# ====================== 展示配置（无论是否替换都展示） ======================
echo "📋 配置摘要（默认值）"
echo "  工作进程数:    ${WORKER_PROCESSES:-auto}"
echo "  最大连接数:    ${WORKER_CONNECTIONS:-1024}"
echo "  长连接超时:    ${KEEPALIVE_TIMEOUT:-65}s"
echo "  WAF 缓存:      ${WAF_CACHE_SIZE:-5m}"
echo "  WAF 监听:      ${WAF_API_LISTEN:-127.0.0.1:8081}"
echo "  Brotli 状态:   ${REST_BROTLI_STATUS:-on}"
echo "  Brotli 等级:   ${REST_BROTLI_COMP_LEVEL:-6}"
echo "  Gzip 状态:     ${REST_GZIP_STATUS:-on}"
echo "  隐藏版本号:    ${SERVER_TOKENS:-off}"
echo "  最大请求体:    ${CLIENT_MAX_BODY_SIZE:-10m}"
echo ""

# ====================== Nginx 配置校验 ======================
echo "🔍 校验 Nginx 配置..."
openresty -t 2>&1 | sed 's/^/  /'

echo ""
echo "✅ 配置校验通过"
echo "========================================="
echo "🚀 启动 OpenResty..."
echo "========================================="
echo ""

# ====================== 启动 ======================
exec "$@"
```

---

### 2. **自动选择最佳模式**

| 场景 | 之前 | 现在 |
|------|------|------|
| Docker `-v` 挂载 | 手动检测 + 临时文件 | ✅ 自动安全模式 |
| Docker COPY 内置 | 直接使用 -i | ✅ 自动标准模式 |
| K8s ConfigMap | 手动检测 + 临时文件 | ✅ 自动安全模式 |
| 本地开发 | 直接使用 -i | ✅ 自动标准模式 |

### 3. **智能提示信息**

```bash
# 如果检测到挂载卷，stderr 会输出：
# "Info: Mounted volume detected, using safe mode automatically"

# 脚本可以选择性显示给用户
if grep -q "Mounted volume detected" /tmp/envsubst_stderr; then
    echo "✅ 配置替换完成（自动安全模式）"
fi
```

---

## 🔧 可选：更简洁的版本

如果您不需要显示智能检测提示，可以进一步简化：

```bash
#!/bin/sh
set -eo pipefail

NGINX_CONF="/usr/local/openresty/nginx/conf/nginx.conf"

echo "========================================="
echo "🔧 OpenResty 动态配置初始化"
echo "========================================="

if [ -f "$NGINX_CONF" ] && command -v envsubst >/dev/null 2>&1; then
    echo "🔄 正在应用环境变量到 nginx.conf..."
    envsubst --keep-undefined --in-place "$NGINX_CONF"
    echo "✅ 配置替换完成"
else
    echo "⚠️  跳过变量替换"
fi

echo ""
echo "📋 配置摘要（默认值）"
echo "  工作进程数:    ${WORKER_PROCESSES:-auto}"
echo "  最大连接数:    ${WORKER_CONNECTIONS:-1024}"
echo "  ..."
echo ""

echo "🔍 校验 Nginx 配置..."
openresty -t 2>&1 | sed 's/^/  /'

echo ""
echo "✅ 配置校验通过"
echo "========================================="
echo "🚀 启动 OpenResty..."
echo "========================================="

exec "$@"
```

---

## 📊 对比总结

| 特性 | 旧版本 | 新版本 (v2.1.0) |
|------|--------|----------------|
| **代码行数** | ~70 行 | ~15 行 |
| **复杂度** | 高（手动检测） | 低（自动检测） |
| **维护成本** | 高 | 低 |
| **错误处理** | 复杂 | 简单 |
| **兼容性** | 需手动适配 | 自动适配 |
| **性能** | 相同 | 相同 |

---

## 💡 使用建议

### 推荐：完整版本（带提示）

适合生产环境，用户可以清楚看到发生了什么。

### 极简版本

适合内部使用或日志已经足够详细的场景。

### 调试版本

如果需要详细调试信息：

```bash
envsubst --keep-undefined --in-place --debug "$NGINX_CONF"
```

---

**现在您的入口脚本更加简洁、可靠，并且充分利用了 envsubst v2.1.0 的智能特性！** 🎉

