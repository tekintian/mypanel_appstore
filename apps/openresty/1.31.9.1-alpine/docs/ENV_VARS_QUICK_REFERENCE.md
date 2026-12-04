# OpenResty WAF 环境变量 - 快速参考

**版本**: v3.1
**更新日期**: 2026-04-19

---

## 🚀 快速开始

### 最小化部署（使用所有默认值）

```bash
docker run -d --name openresty-waf -p 80:80 mypanel/openresty:waf-v3.1
```

---

### 常用配置示例

#### 性能优化
```bash
-e WORKER_PROCESSES=auto \
-e WORKER_CONNECTIONS=2048 \
-e KEEPALIVE_TIMEOUT=90
```

#### 安全加固
```bash
-e SERVER_TOKENS=off \
-e CLIENT_MAX_BODY_SIZE=20m \
-e WAF_CC_WINDOW=60 \
-e WAF_CC_BAN_DURATION=300
```

#### 视频网站
```bash
-e CLIENT_MAX_BODY_SIZE=100m \
-e WAF_STATIC_EXTRA_EXTS="mp4,avi,mov" \
-e REST_BROTLI_COMP_LEVEL=4
```

---

## 📋 环境变量速查表

### Nginx 核心（6个）

| 变量 | 默认值 | 说明 |
|------|--------|------|
| `WORKER_PROCESSES` | `auto` | Worker 进程数 |
| `WORKER_CONNECTIONS` | `1024` | 单 worker 连接数 |
| `KEEPALIVE_TIMEOUT` | `65` | Keepalive 超时(秒) |
| `SERVER_TOKENS` | `off` | 显示服务器版本 |
| `CLIENT_MAX_BODY_SIZE` | `10m` | 请求体大小限制 |
| `REST_GZIP_COMP_LEVEL` | `6` | Gzip 压缩级别(1-9) |

---

### WAF 缓存（3个）

| 变量 | 默认值 | 说明 |
|------|--------|------|
| `WAF_CACHE_SIZE` | `5m` | WAF 共享内存大小 |
| `WAF_API_LISTEN` | `127.0.0.1:8081` | API 监听地址 |
| `WAF_API_SERVER_NAME` | `localhost` | API 服务器名 |

---

### WAF CC 防护（2个）

| 变量 | 默认值 | 说明 |
|------|--------|------|
| `WAF_CC_WINDOW` | `60` | 检测窗口(秒) |
| `WAF_CC_BAN_DURATION` | `300` | 封禁时长(秒) |

---

### WAF 静态资源（1个）

| 变量 | 默认值 | 说明 | 示例 |
|------|--------|------|------|
| `WAF_STATIC_EXTRA_EXTS` | _(空)_ | 额外扩展名 | `mp4,avi,mov` |

---

### WAF 检测开关（9个）

| 变量 | 默认值 | 说明 |
|------|--------|------|
| `WAF_DEFAULT_CC_ENABLED` | `true` | CC 防护 |
| `WAF_DEFAULT_SQLI_ENABLED` | `true` | SQL 注入检测 |
| `WAF_DEFAULT_XSS_ENABLED` | `true` | XSS 检测 |
| `WAF_DEFAULT_PATH_TRAVERSAL_ENABLED` | `true` | 路径遍历检测 |
| `WAF_DEFAULT_CMD_INJECTION_ENABLED` | `true` | 命令注入检测 |
| `WAF_DEFAULT_FILE_INCLUSION_ENABLED` | `true` | 文件包含检测 |
| `WAF_DEFAULT_UA_CHECK_ENABLED` | `true` | UA 检查 |
| `WAF_DEFAULT_ADAPTIVE_LEARNING_ENABLED` | `true` | 自适应学习 |
| `WAF_DEFAULT_IP_PROFILE_ENABLED` | `true` | IP 画像 |

---

### 压缩配置（3个）

| 变量 | 默认值 | 说明 |
|------|--------|------|
| `REST_BROTLI_STATUS` | `on` | Brotli 开关 |
| `REST_BROTLI_COMP_LEVEL` | `6` | Brotli 级别(1-11) |
| `REST_GZIP_STATUS` | `on` | Gzip 开关 |

---

## 💡 使用技巧

### 1. 布尔值格式

✅ **支持**: `true`, `false`, `1`, `0`, `yes`, `no` (小写)
❌ **不支持**: `True`, `TRUE`, `on`, `off`

---

### 2. 数值格式

✅ **正确**: `WORKER_CONNECTIONS=2048`
❌ **错误**: `WORKER_CONNECTIONS=2048s` (不要带单位)

---

### 3. 字符串格式

✅ **正确**: `WAF_STATIC_EXTRA_EXTS="mp4,avi,mov"`
❌ **错误**: `WAF_STATIC_EXTRA_EXTS=".mp4,.avi"` (不要加点号)

---

### 4. 逗号 vs 竖线

对于 `WAF_STATIC_EXTRA_EXTS`，两种格式都支持：

```bash
# 逗号分隔（推荐，更自然）
WAF_STATIC_EXTRA_EXTS="mp4,avi,mov"

# 竖线分隔（也支持）
WAF_STATIC_EXTRA_EXTS="mp4|avi|mov"
```

系统会自动将逗号转换为竖线用于正则表达式。

---

## 🔍 调试命令

### 查看当前配置

```bash
# 进入容器
docker exec -it openresty-waf sh

# 查看生成的配置
cat /usr/local/openresty/nginx/conf/nginx.conf | grep -E "(worker_processes|keepalive)"

# 查看环境变量
env | grep -E "(WAF_|WORKER_|REST_)"
```

---

### 查看启动日志

```bash
docker logs openresty-waf | head -30
```

**预期输出**:
```
=========================================
🔧 OpenResty Configuration Generator
=========================================
📋 Active Configuration:
   Worker Processes:    auto
   Worker Connections:  1024
   Keepalive Timeout:   65s
   ...
```

---

### 测试配置

```bash
# 测试 Nginx 配置
docker exec openresty-waf openresty -t

# 测试 WAF 规则
curl "http://localhost/?id=1%20OR%201=1"  # SQL 注入测试
curl "http://localhost/test.mp4"           # 静态资源测试
```

---

## 📊 推荐配置

### 生产环境

```bash
WORKER_PROCESSES=auto
WORKER_CONNECTIONS=2048
KEEPALIVE_TIMEOUT=90
SERVER_TOKENS=off
CLIENT_MAX_BODY_SIZE=20m
WAF_CACHE_SIZE=10m
WAF_CC_WINDOW=60
WAF_CC_BAN_DURATION=300
REST_BROTLI_COMP_LEVEL=6
REST_GZIP_COMP_LEVEL=6
```

---

### 开发环境

```bash
WORKER_PROCESSES=1
SERVER_TOKENS=on              # 显示版本便于调试
WAF_CACHE_SIZE=5m
```

---

### 高流量站点

```bash
WORKER_PROCESSES=auto
WORKER_CONNECTIONS=4096
KEEPALIVE_TIMEOUT=120
WAF_CACHE_SIZE=20m
WAF_CC_WINDOW=120             # 更宽松的 CC 检测
```

---

## ⚠️ 注意事项

1. **修改配置后需要重启容器**
   ```bash
   docker restart openresty-waf
   ```

2. **布尔值区分大小写**
   - ✅ `true` / `false`
   - ❌ `True` / `FALSE`

3. **数值不要带单位**
   - ✅ `KEEPALIVE_TIMEOUT=90`
   - ❌ `KEEPALIVE_TIMEOUT=90s`

4. **扩展名不要加点号**
   - ✅ `mp4,avi,mov`
   - ❌ `.mp4,.avi,.mov`

---

## 📚 完整文档

- [ENVIRONMENT_VARIABLES_USAGE.md](./ENVIRONMENT_VARIABLES_USAGE.md) - 详细使用指南
- [IMPLEMENTATION_SUMMARY_v3.1.md](./IMPLEMENTATION_SUMMARY_v3.1.md) - 实施总结

---

**快速参考版本**: v1.0
**最后更新**: 2026-04-19
