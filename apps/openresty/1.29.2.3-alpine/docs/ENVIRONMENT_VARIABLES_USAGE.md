# OpenResty WAF 环境变量使用指南

**版本**: v3.1
**更新日期**: 2026-04-19
**状态**: ✅ 已实施

---

## 🎯 核心设计理念

### ✨ 利用 `${VAR:-default}` 语法

增强版 envsubst 支持 bash 风格的默认值语法，我们充分利用这一特性：

```nginx
# nginx.conf.template - 模板即文档
worker_processes ${WORKER_PROCESSES:-auto};
keepalive_timeout ${KEEPALIVE_TIMEOUT:-65};
server_tokens ${SERVER_TOKENS:-off};
```

**优势**:
- ✅ **无需在 entrypoint 中声明默认值**
- ✅ **默认值在模板中一目了然**
- ✅ **减少代码冗余**
- ✅ **降低维护成本**

---

## 📋 环境变量清单

### Nginx 核心参数

| 变量名 | 默认值 | 说明 | 示例 |
|--------|--------|------|------|
| `WORKER_PROCESSES` | `auto` | Worker 进程数 | `4`, `8`, `auto` |
| `WORKER_CONNECTIONS` | `1024` | 单 worker 最大连接数 | `2048`, `4096` |
| `KEEPALIVE_TIMEOUT` | `65` | Keepalive 超时（秒） | `30`, `120` |
| `SERVER_TOKENS` | `off` | 显示服务器版本 | `on`, `off` |
| `CLIENT_MAX_BODY_SIZE` | `10m` | 请求体大小限制 | `50m`, `100m` |
| `REST_GZIP_COMP_LEVEL` | `6` | Gzip 压缩级别 (1-9) | `4`, `6`, `9` |

---

### WAF 缓存配置

| 变量名 | 默认值 | 说明 | 示例 |
|--------|--------|------|------|
| `WAF_CACHE_SIZE` | `5m` | WAF 共享内存大小 | `10m`, `20m`, `50m` |
| `WAF_API_LISTEN` | `127.0.0.1:8081` | WAF API 监听地址 | `0.0.0.0:8081` |
| `WAF_API_SERVER_NAME` | `localhost` | WAF API 服务器名 | `waf.local` |

---

### WAF 安全参数

| 变量名 | 默认值 | 说明 | 示例 |
|--------|--------|------|------|
| `WAF_CC_WINDOW` | `60` | CC 检测窗口（秒） | `30`, `120` |
| `WAF_CC_BAN_DURATION` | `300` | CC 封禁时长（秒） | `60`, `600` |
| `WAF_STATIC_EXTRA_EXTS` | _(空)_ | 额外静态资源扩展名 | `mp4,avi,mov` |

---

### WAF 默认检测开关

| 变量名 | 默认值 | 说明 | 可选值 |
|--------|--------|------|--------|
| `WAF_DEFAULT_CC_ENABLED` | `true` | CC 防护 | `true`, `false` |
| `WAF_DEFAULT_SQLI_ENABLED` | `true` | SQL 注入检测 | `true`, `false` |
| `WAF_DEFAULT_XSS_ENABLED` | `true` | XSS 检测 | `true`, `false` |
| `WAF_DEFAULT_PATH_TRAVERSAL_ENABLED` | `true` | 路径遍历检测 | `true`, `false` |
| `WAF_DEFAULT_CMD_INJECTION_ENABLED` | `true` | 命令注入检测 | `true`, `false` |
| `WAF_DEFAULT_FILE_INCLUSION_ENABLED` | `true` | 文件包含检测 | `true`, `false` |
| `WAF_DEFAULT_UA_CHECK_ENABLED` | `true` | User-Agent 检查 | `true`, `false` |
| `WAF_DEFAULT_ADAPTIVE_LEARNING_ENABLED` | `true` | 自适应学习 | `true`, `false` |
| `WAF_DEFAULT_IP_PROFILE_ENABLED` | `true` | IP 行为画像 | `true`, `false` |

---

### 压缩配置

| 变量名 | 默认值 | 说明 | 示例 |
|--------|--------|------|------|
| `REST_BROTLI_STATUS` | `on` | Brotli 压缩开关 | `on`, `off` |
| `REST_BROTLI_COMP_LEVEL` | `6` | Brotli 压缩级别 (1-11) | `4`, `6`, `9` |
| `REST_GZIP_STATUS` | `on` | Gzip 压缩开关 | `on`, `off` |

---

## 🚀 使用示例

### 示例 1: 基础部署（使用所有默认值）

```bash
docker run -d \
  --name openresty-waf \
  -p 80:80 \
  -p 443:443 \
  mypanel/openresty:waf-v3.1
```

**效果**: 所有参数使用模板中的默认值

---

### 示例 2: 性能优化部署

```bash
docker run -d \
  --name openresty-waf \
  -p 80:80 \
  -p 443:443 \
  -e WORKER_PROCESSES=8 \
  -e WORKER_CONNECTIONS=4096 \
  -e KEEPALIVE_TIMEOUT=120 \
  -e WAF_CACHE_SIZE=20m \
  mypanel/openresty:waf-v3.1
```

**适用场景**:
- 高并发网站
- 多核 CPU 服务器
- 需要长连接保持的 API 服务

---

### 示例 3: 安全加固部署

```bash
docker run -d \
  --name openresty-waf \
  -p 80:80 \
  -p 443:443 \
  -e SERVER_TOKENS=off \
  -e CLIENT_MAX_BODY_SIZE=5m \
  -e WAF_CC_WINDOW=30 \
  -e WAF_CC_BAN_DURATION=600 \
  -e WAF_DEFAULT_SQLI_ENABLED=true \
  -e WAF_DEFAULT_XSS_ENABLED=true \
  mypanel/openresty:waf-v3.1
```

**适用场景**:
- 对外公开的 Web 应用
- 需要严格安全防护的场景
- API 接口保护

---

### 示例 4: 视频网站部署

```bash
docker run -d \
  --name openresty-waf \
  -p 80:80 \
  -p 443:443 \
  -e CLIENT_MAX_BODY_SIZE=100m \
  -e WAF_STATIC_EXTRA_EXTS="mp4,avi,mov,wmv,flv" \
  -e REST_BROTLI_COMP_LEVEL=4 \
  mypanel/openresty:waf-v3.1
```

**说明**:
- `CLIENT_MAX_BODY_SIZE=100m`: 允许大文件上传
- `WAF_STATIC_EXTRA_EXTS`: 放行视频格式，避免误拦截
- `REST_BROTLI_COMP_LEVEL=4`: 降低压缩级别，减少 CPU 占用

---

### 示例 5: Docker Compose 部署

```yaml
version: '3.8'

services:
  openresty-waf:
    image: ghcr.io/tekintian/openresty:waf-v3.1
    container_name: openresty-waf
    ports:
      - "80:80"
      - "443:443"
    environment:
      # 性能优化
      - WORKER_PROCESSES=auto
      - WORKER_CONNECTIONS=2048
      - KEEPALIVE_TIMEOUT=90

      # WAF 配置
      - WAF_CACHE_SIZE=10m
      - WAF_CC_WINDOW=60
      - WAF_CC_BAN_DURATION=300

      # 安全加固
      - SERVER_TOKENS=off
      - CLIENT_MAX_BODY_SIZE=20m

      # 压缩配置
      - REST_BROTLI_STATUS=on
      - REST_BROTLI_COMP_LEVEL=6
      - REST_GZIP_STATUS=on
      - REST_GZIP_COMP_LEVEL=6

    volumes:
      - ./data:/opt/mypanel/mypanel/runtime

    restart: unless-stopped
```

---

## 🔧 高级用法

### 1. WAF 静态资源扩展名

**用途**: 添加额外的静态资源类型，避免被 WAF 拦截

**格式**: 逗号分隔的扩展名列表（不含点号）

**示例**:
```bash
# 添加视频格式
WAF_STATIC_EXTRA_EXTS="mp4,avi,mov"

# 添加字体和文档格式
WAF_STATIC_EXTRA_EXTS="woff2,ttf,eot,pdf,docx,xlsx"

# 多种格式混合
WAF_STATIC_EXTRA_EXTS="mp4,webm,ogg,woff2,ttf"
```

**生成的正则表达式**:
```lua
-- 基础: css|js|jpg|jpeg|png|gif|ico|svg|woff|woff2|pdf|doc|xls
-- 额外: mp4,avi,mov
-- 最终: \.(css|js|jpg|...|xls|mp4|avi|mov)$
```

**注意**:
- ✅ 支持逗号分隔（自动转换为竖线）
- ✅ 也支持直接传入竖线分隔：`mp4|avi|mov`
- ❌ 不要包含点号：`mp4` 而非 `.mp4`

---

### 2. WAF 检测开关组合

**场景 A: 只启用核心检测**
```bash
-e WAF_DEFAULT_SQLI_ENABLED=true \
-e WAF_DEFAULT_XSS_ENABLED=true \
-e WAF_DEFAULT_CC_ENABLED=true \
-e WAF_DEFAULT_PATH_TRAVERSAL_ENABLED=false \
-e WAF_DEFAULT_CMD_INJECTION_ENABLED=false \
-e WAF_DEFAULT_FILE_INCLUSION_ENABLED=false
```

**场景 B: 禁用所有检测（仅记录日志）**
```bash
-e WAF_DEFAULT_SQLI_ENABLED=false \
-e WAF_DEFAULT_XSS_ENABLED=false \
-e WAF_DEFAULT_CC_ENABLED=false \
-e WAF_DEFAULT_PATH_TRAVERSAL_ENABLED=false \
-e WAF_DEFAULT_CMD_INJECTION_ENABLED=false \
-e WAF_DEFAULT_FILE_INCLUSION_ENABLED=false
```

**场景 C: 启用全部检测（最严格）**
```bash
# 全部为 true（默认值），无需设置
```

---

### 3. CC 防护调优

**宽松模式**（适合高流量站点）:
```bash
-e WAF_CC_WINDOW=120 \        # 2分钟窗口
-e WAF_CC_BAN_DURATION=60     # 封禁1分钟
```

**标准模式**（默认）:
```bash
-e WAF_CC_WINDOW=60 \         # 1分钟窗口
-e WAF_CC_BAN_DURATION=300    # 封禁5分钟
```

**严格模式**（适合低流量站点）:
```bash
-e WAF_CC_WINDOW=30 \         # 30秒窗口
-e WAF_CC_BAN_DURATION=600    # 封禁10分钟
```

---

## 📊 配置优先级

### 优先级顺序（从高到低）

1. **Docker `-e` 参数** - 最高优先级
2. **Docker Compose `environment`** - 中等优先级
3. **模板默认值 `${VAR:-default}`** - 最低优先级

**示例**:
```bash
# 模板中: worker_processes ${WORKER_PROCESSES:-auto}

# 情况 1: 未设置环境变量
docker run mypanel/openresty:waf-v3.1
# 结果: worker_processes auto;

# 情况 2: 设置了环境变量
docker run -e WORKER_PROCESSES=4 mypanel/openresty:waf-v3.1
# 结果: worker_processes 4;
```

---

## 🔍 调试技巧

### 1. 查看当前配置

```bash
# 进入容器
docker exec -it openresty-waf sh

# 查看生成的配置文件
cat /usr/local/openresty/nginx/conf/nginx.conf | grep -E "(worker_processes|keepalive|server_tokens)"

# 查看环境变量
env | grep -E "(WAF_|WORKER_|REST_)"
```

---

### 2. 验证配置生效

```bash
# 测试 Nginx 配置
docker exec openresty-waf openresty -t

# 查看启动日志
docker logs openresty-waf | head -30

# 预期输出:
# =========================================
# 🔧 OpenResty Configuration Generator
# =========================================
# 📋 Active Configuration:
#    Worker Processes:    4
#    Worker Connections:  2048
#    Keepalive Timeout:   90s
#    ...
```

---

### 3. 测试 WAF 规则

```bash
# 测试 SQL 注入拦截
curl "http://localhost/?id=1%20OR%201=1"

# 测试 XSS 拦截
curl "http://localhost/?q=<script>alert(1)</script>"

# 测试 CC 防护（快速多次请求）
for i in {1..200}; do curl -s http://localhost/ > /dev/null; done
```

---

## ⚠️ 注意事项

### 1. 布尔值格式

✅ **支持的格式**:
```bash
WAF_DEFAULT_SQLI_ENABLED=true
WAF_DEFAULT_SQLI_ENABLED=1
WAF_DEFAULT_SQLI_ENABLED=yes
```

❌ **不支持的格式**:
```bash
WAF_DEFAULT_SQLI_ENABLED=True   # 大小写敏感
WAF_DEFAULT_SQLI_ENABLED=TRUE   # 大小写敏感
WAF_DEFAULT_SQLI_ENABLED=on     # 不支持
```

---

### 2. 数值格式

✅ **正确**:
```bash
WORKER_CONNECTIONS=2048
KEEPALIVE_TIMEOUT=90
```

❌ **错误**:
```bash
WORKER_CONNECTIONS=2048s    # 不要带单位
KEEPALIVE_TIMEOUT=90sec     # 不要带单位
```

---

### 3. 字符串格式

✅ **正确**:
```bash
WAF_STATIC_EXTRA_EXTS="mp4,avi,mov"
CLIENT_MAX_BODY_SIZE=50m
```

❌ **错误**:
```bash
WAF_STATIC_EXTRA_EXTS=".mp4,.avi,.mov"  # 不要加点号
CLIENT_MAX_BODY_SIZE=50                 # 需要单位
```

---

## 📝 最佳实践

### 1. 生产环境推荐配置

```bash
# 性能
WORKER_PROCESSES=auto
WORKER_CONNECTIONS=2048
KEEPALIVE_TIMEOUT=90

# 安全
SERVER_TOKENS=off
CLIENT_MAX_BODY_SIZE=20m

# WAF
WAF_CACHE_SIZE=10m
WAF_CC_WINDOW=60
WAF_CC_BAN_DURATION=300

# 压缩
REST_BROTLI_STATUS=on
REST_BROTLI_COMP_LEVEL=6
REST_GZIP_STATUS=on
REST_GZIP_COMP_LEVEL=6
```

---

### 2. 开发环境推荐配置

```bash
# 简化配置，便于调试
WORKER_PROCESSES=1
SERVER_TOKENS=on              # 显示版本信息，便于调试
WAF_CACHE_SIZE=5m
```

---

### 3. 高可用集群配置

```yaml
# 所有节点使用相同的 WAF 配置
environment:
  - WAF_CACHE_SIZE=20m
  - WAF_CC_WINDOW=60
  - WAF_CC_BAN_DURATION=300
  - WAF_DEFAULT_SQLI_ENABLED=true
  - WAF_DEFAULT_XSS_ENABLED=true

# 根据节点性能调整 worker
  - WORKER_PROCESSES=auto
  - WORKER_CONNECTIONS=4096
```

---

## 🎯 总结

### 核心优势

✅ **简洁**: 无需在 entrypoint 中声明默认值
✅ **清晰**: 模板中直接看到默认值
✅ **灵活**: 只需覆盖需要修改的参数
✅ **可靠**: Lua 代码直接读取环境变量

### 关键要点

1. **Nginx 参数**: 使用 `${VAR:-default}` 语法在模板中设置默认值
2. **WAF 参数**: Lua 代码通过 `os.getenv()` 读取，支持默认值
3. **布尔值**: 使用 `true/false/1/0/yes/no`（小写）
4. **数值**: 不带单位，纯数字
5. **字符串**: 按格式要求，注意分隔符

---

**文档版本**: v1.0
**最后更新**: 2026-04-19
**维护者**: MyPanel Team
