# OpenResty WAF 环境变量配置分析与建议

**分析日期**: 2026-04-19
**版本**: v3.0
**状态**: 📋 分析报告

---

## 📊 当前环境变量清单

### ✅ 已实现的环境变量

| 变量名 | 默认值 | 用途 | 位置 |
|--------|--------|------|------|
| `WAF_CACHE_SIZE` | `5m` | WAF 共享内存大小 | nginx.conf.template:96 |
| `WAF_API_LISTEN` | `127.0.0.1:8081` | WAF 管理 API 监听地址 | nginx.conf.template:100 |
| `WAF_API_SERVER_NAME` | `localhost` | WAF API 服务器名称 | nginx.conf.template:101 |
| `REST_BROTLI_STATUS` | `on` | Brotli 压缩开关 | nginx.conf.template:85 |
| `REST_BROTLI_COMP_LEVEL` | `6` | Brotli 压缩级别 (1-11) | nginx.conf.template:86 |
| `REST_GZIP_STATUS` | `on` | Gzip 压缩开关 | nginx.conf.template:90 |

**总计**: 6 个环境变量

---

## 🔍 需要增加的环境变量分析

### 🎯 高优先级（强烈建议添加）

#### 1. **Worker 进程数** ⭐⭐⭐⭐⭐

**当前配置**: `nginx.conf.template:20` (注释状态)
```nginx
#worker_processes 1;
```

**建议添加**:
```bash
WORKER_PROCESSES=auto  # auto, 1, 2, 4, 8...
```

**理由**:
- ✅ 直接影响并发处理能力
- ✅ 不同硬件配置需要不同设置
- ✅ Docker 环境中常用 `auto` 或根据 CPU 核心数调整
- ✅ 性能调优关键参数

**模板修改**:
```nginx
worker_processes ${WORKER_PROCESSES};
```

**entrypoint 默认值**:
```bash
export WORKER_PROCESSES=${WORKER_PROCESSES:-auto}
```

---

#### 2. **Worker 连接数** ⭐⭐⭐⭐⭐

**当前配置**: `nginx.conf.template:35` (硬编码)
```nginx
worker_connections  1024;
```

**建议添加**:
```bash
WORKER_CONNECTIONS=1024  # 1024, 2048, 4096, 8192...
```

**理由**:
- ✅ 决定单 worker 最大并发连接数
- ✅ 高流量场景需要调整
- ✅ 与 `worker_processes` 共同决定总并发能力
- ✅ 公式: 总并发 = worker_processes × worker_connections

**模板修改**:
```nginx
events {
    worker_connections  ${WORKER_CONNECTIONS};
}
```

**entrypoint 默认值**:
```bash
export WORKER_CONNECTIONS=${WORKER_CONNECTIONS:-1024}
```

---

#### 3. **Keepalive 超时时间** ⭐⭐⭐⭐

**当前配置**: `nginx.conf.template:82` (硬编码)
```nginx
keepalive_timeout  65;
```

**建议添加**:
```bash
KEEPALIVE_TIMEOUT=65  # 秒，推荐 60-120
```

**理由**:
- ✅ 影响长连接保持时间
- ✅ API 服务可能需要更长的 keepalive
- ✅ 短连接场景可以降低以减少资源占用
- ✅ 性能优化重要参数

**模板修改**:
```nginx
keepalive_timeout  ${KEEPALIVE_TIMEOUT};
```

**entrypoint 默认值**:
```bash
export KEEPALIVE_TIMEOUT=${KEEPALIVE_TIMEOUT:-65}
```

---

#### 4. **CC 防护封禁时长** ⭐⭐⭐⭐

**当前配置**: `waf/cc_protection.lua:33` (硬编码)
```lua
ngx.shared.waf_cache:set(ban_key, "1", 300)  -- 300秒 = 5分钟
```

**建议添加**:
```bash
WAF_CC_BAN_DURATION=300  # 秒，推荐 60-600
```

**理由**:
- ✅ 安全策略关键参数
- ✅ 不同业务场景需要不同封禁时长
- ✅ 避免误封影响用户体验
- ✅ 可通过环境变量动态调整

**实现方案**:
在 `docker-entrypoint.sh` 中生成 Lua 配置文件：
```bash
cat > /usr/local/openresty/nginx/conf/waf_config.lua <<EOF
return {
    cc_ban_duration = ${WAF_CC_BAN_DURATION:-300},
    cc_window = ${WAF_CC_WINDOW:-60},
}
EOF
```

在 `cc_protection.lua` 中读取：
```lua
local waf_config = require "waf_config"
local ban_duration = waf_config.cc_ban_duration or 300
ngx.shared.waf_cache:set(ban_key, "1", ban_duration)
```

---

#### 5. **CC 防护时间窗口** ⭐⭐⭐⭐

**当前配置**: `waf/cc_protection.lua:7` (硬编码)
```lua
local window = 60 -- 60秒窗口
```

**建议添加**:
```bash
WAF_CC_WINDOW=60  # 秒，推荐 30-120
```

**理由**:
- ✅ 与 `WAF_CC_BAN_DURATION` 配合使用
- ✅ 定义 CC 检测的时间窗口
- ✅ 短时间窗口更敏感，长时间窗口更宽松

**实现方案**: 同上，通过 `waf_config.lua` 传递

---

#### 6. **日志格式选择** ⭐⭐⭐

**当前配置**: `nginx.conf.template:53-68` (注释状态)
```nginx
# log_format nginxlog_json escape=json '{ ... }';
# access_log /dev/stdout nginxlog_json;
```

**建议添加**:
```bash
ACCESS_LOG_FORMAT=text  # text, json
ACCESS_LOG_PATH=/dev/stdout  # /dev/stdout, /var/log/nginx/access.log
```

**理由**:
- ✅ JSON 格式便于 ELK/Splunk 等日志系统解析
- ✅ Text 格式更节省空间
- ✅ 路径可配置便于调试和归档
- ✅ 云原生环境通常输出到 stdout

**模板修改**:
```nginx
# 条件判断需要在 entrypoint 中处理
# 如果 ACCESS_LOG_FORMAT=json，则启用 JSON 格式
```

**实现方案**: 在 entrypoint 中根据变量生成不同的配置段

---

### 🎯 中优先级（建议添加）

#### 7. **Server Tokens** ⭐⭐⭐

**当前配置**: `nginx.conf.template:139` (注释状态)
```nginx
# server_tokens off;
```

**建议添加**:
```bash
SERVER_TOKENS=off  # on, off
```

**理由**:
- ✅ 安全最佳实践（隐藏版本号）
- ✅ 减少信息泄露
- ✅ 简单但重要的安全加固

**模板修改**:
```nginx
server_tokens ${SERVER_TOKENS};
```

**entrypoint 默认值**:
```bash
export SERVER_TOKENS=${SERVER_TOKENS:-off}
```

---

#### 8. **Client Body 大小限制** ⭐⭐⭐

**当前配置**: 未设置（使用默认 1m）

**建议添加**:
```bash
CLIENT_MAX_BODY_SIZE=10m  # 1m, 10m, 50m, 100m...
```

**理由**:
- ✅ 文件上传场景需要调整
- ✅ API 服务可能需要更大的请求体
- ✅ 防止超大请求攻击

**模板修改**:
```nginx
http {
    client_max_body_size ${CLIENT_MAX_BODY_SIZE};
}
```

**entrypoint 默认值**:
```bash
export CLIENT_MAX_BODY_SIZE=${CLIENT_MAX_BODY_SIZE:-10m}
```

---

#### 9. **Proxy 超时时间** ⭐⭐⭐

**当前配置**: 未设置（使用默认值）

**建议添加**:
```bash
PROXY_CONNECT_TIMEOUT=60   # 秒
PROXY_READ_TIMEOUT=60      # 秒
PROXY_SEND_TIMEOUT=60      # 秒
```

**理由**:
- ✅ 后端服务响应慢时需要调整
- ✅ 避免过早超时导致请求失败
- ✅ 长耗时操作（如 AI 推理）需要更长超时

**模板修改**:
```nginx
http {
    proxy_connect_timeout ${PROXY_CONNECT_TIMEOUT};
    proxy_read_timeout ${PROXY_READ_TIMEOUT};
    proxy_send_timeout ${PROXY_SEND_TIMEOUT};
}
```

**entrypoint 默认值**:
```bash
export PROXY_CONNECT_TIMEOUT=${PROXY_CONNECT_TIMEOUT:-60}
export PROXY_READ_TIMEOUT=${PROXY_READ_TIMEOUT:-60}
export PROXY_SEND_TIMEOUT=${PROXY_SEND_TIMEOUT:-60}
```

---

#### 10. **Gzip 压缩级别** ⭐⭐⭐

**当前配置**: 未设置（使用默认 1）

**建议添加**:
```bash
REST_GZIP_COMP_LEVEL=6  # 1-9，推荐 4-6
```

**理由**:
- ✅ 与 `REST_BROTLI_COMP_LEVEL` 对称
- ✅ 平衡压缩率和 CPU 占用
- ✅ 不同场景需要不同级别

**模板修改**:
```nginx
gzip_comp_level ${REST_GZIP_COMP_LEVEL};
```

**entrypoint 默认值**:
```bash
export REST_GZIP_COMP_LEVEL=${REST_GZIP_COMP_LEVEL:-6}
```

---

### 🎯 低优先级（可选添加）

#### 11. **WAF 静态资源放行模式** ⭐⭐

**当前配置**: `waf/core.lua:29-30` (硬编码正则)
```lua
"\\.(css|js|jpg|jpeg|png|gif|ico|svg|woff|woff2|pdf|doc|xls)$"
```

**建议添加**:
```bash
WAF_STATIC_EXTENSIONS=css,js,jpg,jpeg,png,gif,ico,svg,woff,woff2,pdf,doc,xls
```

**理由**:
- ✅ 自定义静态资源类型
- ✅ 特殊业务可能需要额外放行
- ⚠️ 实现较复杂，需要解析 CSV 并生成正则

---

#### 12. **WAF 默认检测开关** ⭐⭐

**当前配置**: `waf/core.lua:64-77` (硬编码默认值)
```lua
{
    sqli_enabled = true,
    xss_enabled = true,
    cc_enabled = true,
    ...
}
```

**建议添加**:
```bash
WAF_DEFAULT_SQLI_ENABLED=true
WAF_DEFAULT_XSS_ENABLED=true
WAF_DEFAULT_CC_ENABLED=true
WAF_DEFAULT_PATH_TRAVERSAL_ENABLED=true
WAF_DEFAULT_CMD_INJECTION_ENABLED=true
```

**理由**:
- ✅ 灵活控制默认启用的检测项
- ✅ 某些场景可能只需要部分检测
- ⚠️ 实现较复杂，需要通过配置文件传递

---

#### 13. **Brotli/Gzip MIME 类型** ⭐⭐

**当前配置**: `nginx.conf.template:87,91` (硬编码)
```nginx
brotli_types text/plain text/css application/json ...;
gzip_types text/plain text/css application/json ...;
```

**建议添加**:
```bash
COMPRESS_TYPES="text/plain text/css application/json application/javascript ..."
```

**理由**:
- ✅ 自定义需要压缩的 MIME 类型
- ⚠️ 字符串较长，环境变量不太友好
- ⚠️ 大多数场景默认值已足够

---

## 📋 完整建议清单

### 必须添加（高优先级）

| # | 变量名 | 默认值 | 影响范围 | 实施难度 |
|---|--------|--------|---------|---------|
| 1 | `WORKER_PROCESSES` | `auto` | 性能 | 🟢 简单 |
| 2 | `WORKER_CONNECTIONS` | `1024` | 性能 | 🟢 简单 |
| 3 | `KEEPALIVE_TIMEOUT` | `65` | 性能 | 🟢 简单 |
| 4 | `WAF_CC_BAN_DURATION` | `300` | 安全 | 🟡 中等 |
| 5 | `WAF_CC_WINDOW` | `60` | 安全 | 🟡 中等 |

### 建议添加（中优先级）

| # | 变量名 | 默认值 | 影响范围 | 实施难度 |
|---|--------|--------|---------|---------|
| 6 | `ACCESS_LOG_FORMAT` | `text` | 运维 | 🟡 中等 |
| 7 | `SERVER_TOKENS` | `off` | 安全 | 🟢 简单 |
| 8 | `CLIENT_MAX_BODY_SIZE` | `10m` | 功能 | 🟢 简单 |
| 9 | `PROXY_CONNECT_TIMEOUT` | `60` | 功能 | 🟢 简单 |
| 10 | `PROXY_READ_TIMEOUT` | `60` | 功能 | 🟢 简单 |
| 11 | `PROXY_SEND_TIMEOUT` | `60` | 功能 | 🟢 简单 |
| 12 | `REST_GZIP_COMP_LEVEL` | `6` | 性能 | 🟢 简单 |

### 可选添加（低优先级）

| # | 变量名 | 默认值 | 影响范围 | 实施难度 |
|---|--------|--------|---------|---------|
| 13 | `WAF_STATIC_EXTENSIONS` | `css,js,...` | WAF | 🔴 复杂 |
| 14 | `WAF_DEFAULT_*_ENABLED` | `true` | WAF | 🔴 复杂 |
| 15 | `COMPRESS_TYPES` | `text/...` | 性能 | 🟡 中等 |

---

## 🚀 推荐实施方案

### 阶段 1: 立即可实施（5个变量）

这些变量实施简单，价值高，建议立即添加：

1. `WORKER_PROCESSES`
2. `WORKER_CONNECTIONS`
3. `KEEPALIVE_TIMEOUT`
4. `SERVER_TOKENS`
5. `CLIENT_MAX_BODY_SIZE`

**预期收益**:
- ✅ 性能可调优
- ✅ 安全加固
- ✅ 适应不同部署场景
- ✅ 实施成本低（<30分钟）

---

### 阶段 2: WAF 安全参数（2个变量）

需要创建 Lua 配置文件：

1. `WAF_CC_BAN_DURATION`
2. `WAF_CC_WINDOW`

**实施步骤**:
1. 在 entrypoint 中生成 `waf_config.lua`
2. 修改 `cc_protection.lua` 读取配置
3. 测试验证

**预期收益**:
- ✅ 安全策略可动态调整
- ✅ 无需重新构建镜像
- ✅ 实施成本中等（1-2小时）

---

### 阶段 3: 高级功能（可选）

根据实际需求决定是否实施：

- Proxy 超时时间
- 日志格式选择
- Gzip 压缩级别

---

## 💡 最佳实践建议

### 1. 环境变量命名规范

✅ **推荐**:
```bash
# Nginx 核心参数
WORKER_PROCESSES=auto
WORKER_CONNECTIONS=1024

# WAF 相关参数（带前缀）
WAF_CACHE_SIZE=5m
WAF_CC_BAN_DURATION=300

# 压缩相关参数（带前缀）
REST_BROTLI_STATUS=on
REST_GZIP_COMP_LEVEL=6
```

❌ **避免**:
```bash
WORKERS=auto          # 不明确
CC_TIME=300           # 缺少上下文
SIZE=5m               # 太通用
```

---

### 2. 默认值选择原则

**保守原则**: 选择最安全、最通用的默认值

| 参数 | 保守默认值 | 激进默认值 | 推荐 |
|------|-----------|-----------|------|
| WORKER_PROCESSES | `1` | `auto` | `auto` ✅ |
| WORKER_CONNECTIONS | `512` | `8192` | `1024` ✅ |
| KEEPALIVE_TIMEOUT | `30` | `120` | `65` ✅ |
| CLIENT_MAX_BODY_SIZE | `1m` | `100m` | `10m` ✅ |

---

### 3. 文档化要求

每个新增环境变量都应该在文档中说明：

```markdown
## WORKER_PROCESSES

**类型**: String
**默认值**: `auto`
**可选值**: `auto`, `1`, `2`, `4`, `8`, ...
**描述**: Nginx worker 进程数量。设置为 `auto` 时自动使用 CPU 核心数。
**示例**:
```bash
docker run -e WORKER_PROCESSES=4 mypanel/openresty:waf-v3.0
```
**注意**:
- 对于容器环境，建议使用 `auto`
- 对于专用服务器，可以手动指定以优化性能
```

---

## 📊 总结

### 当前状态
- ✅ 已有 6 个环境变量
- ✅ 覆盖 WAF 缓存、API、压缩等核心功能

### 建议新增
- 🎯 **阶段 1**: 5 个高优先级变量（性能 + 安全）
- 🎯 **阶段 2**: 2 个 WAF 安全参数
- 🎯 **阶段 3**: 可选的高级功能

### 预期收益
- ✅ **性能可调优**: Worker 进程、连接数、超时时间
- ✅ **安全加固**: Server tokens、CC 防护参数
- ✅ **灵活性提升**: 适应不同部署场景
- ✅ **运维友好**: 无需重新构建镜像即可调整

### 实施建议
1. **立即实施**: 阶段 1 的 5 个变量（30分钟内完成）
2. **短期计划**: 阶段 2 的 WAF 参数（1-2小时）
3. **长期优化**: 根据用户反馈决定是否实施阶段 3

---

**文档版本**: v1.0
**最后更新**: 2026-04-19
**维护者**: MyPanel Team
