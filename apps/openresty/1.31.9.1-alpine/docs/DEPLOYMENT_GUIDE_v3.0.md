# WAF 智能分层缓存 - 部署指南 v3.0

**版本**: 3.0.0
**发布日期**: 2026-04-17
**适用对象**: 系统管理员、DevOps 工程师

---

## 📋 目录

1. [概述](#概述)
2. [快速开始](#快速开始)
3. [四种缓存模式详解](#四种缓存模式详解)
4. [配置示例](#配置示例)
5. [监控与告警](#监控与告警)
6. [故障排查](#故障排查)
7. [升级指南](#升级指南)
8. [最佳实践](#最佳实践)

---

## 概述

WAF 智能分层缓存 v3.0 引入了第四种缓存类型——**智能分层缓存**，结合了共享内存的极致性能和文件/Redis 的持久化能力。

### 核心特性

✅ **四种缓存类型**: 共享内存 / 文件缓存 / Redis / 智能分层
✅ **智能分层架构**: L1 shared_dict + L2 File/Redis
✅ **自动同步机制**: L2 → L1 回填，重启自动恢复
✅ **Prometheus 监控**: 完整的指标暴露
✅ **零配置启动**: 默认使用共享内存，开箱即用

---

## 快速开始

### 1. 默认部署（零配置）

```bash
# 拉取最新镜像
docker pull mypanel/openresty:waf-v3.0

# 启动容器
docker run -d \
  --name openresty-waf \
  -p 80:80 \
  -p 443:443 \
  mypanel/openresty:waf-v3.0
```

**说明**: 默认使用共享内存模式，无需任何配置。

---

### 2. 通过 MyPanel 面板配置

1. 登录 MyPanel: `http://your-server:4005`
2. 进入 **网站 → WAF 缓存配置**
3. 选择缓存类型：
   - ○ 共享内存
   - ○ 文件缓存
   - ○ Redis
   - ○ **智能分层缓存** ⭐ 推荐
4. 点击 **保存并同步**

---

## 四种缓存模式详解

### 1. 共享内存模式

**适用场景**:
- 开发环境
- 小型个人网站 (<10 站点)
- 追求极致性能
- 可接受重启后配置丢失

**配置**:
```yaml
cacheType: shared_dict
sharedDictSize: 5m  # 可选: 2m, 5m, 10m, 20m, 50m
```

**性能**:
- 读取延迟: <1μs
- 写入延迟: <1μs
- 持久化: ❌
- 分布式: ❌

---

### 2. 文件缓存模式

**适用场景**:
- 生产单节点
- 需要配置持久化
- 无外部依赖要求
- 中小规模部署

**配置**:
```yaml
cacheType: file
fileCacheDir: ""  # 留空使用默认运行时目录
fileBackupInterval: 300  # 备份间隔（秒）
```

**性能**:
- 读取延迟: 1-10ms
- 写入延迟: 1-10ms
- 持久化: ✅
- 分布式: ⚠️ 有限

---

### 3. Redis 模式

**适用场景**:
- 多节点集群
- 需要配置同步
- 已有 Redis 基础设施
- 大规模部署

**配置**:
```yaml
cacheType: redis
redisHost: "redis.example.com"
redisPort: 6379
redisDB: 0
redisPassword: "your-password"
redisTimeout: 1000  # 毫秒
redisPoolSize: 100
```

**性能**:
- 读取延迟: 1-5ms
- 写入延迟: 1-5ms
- 持久化: ✅
- 分布式: ✅

---

### 4. 智能分层模式 ⭐ 推荐

**适用场景**:
- **生产环境首选**
- 需要高性能 + 持久化
- 鱼与熊掌兼得
- 自动管理，零运维

#### 方案 A: L2 使用 File

```yaml
cacheType: smart
smartL2Backend: file
fileCacheDir: ""  # 留空使用默认运行时目录
```

**工作流程**:
```
用户请求
    ↓
L1: shared_dict (~1μs) ← Hit (99%+)
    ↓ Miss
L2: File (~1ms) ← Hit
    ↓
回填 L1
    ↓
后续请求全部命中 L1
```

#### 方案 B: L2 使用 Redis

```yaml
cacheType: smart
smartL2Backend: redis
redisHost: "redis.example.com"
redisPort: 6379
redisPassword: "your-password"
```

**工作流程**:
```
用户请求
    ↓
L1: shared_dict (~1μs) ← Hit (99%+)
    ↓ Miss
L2: Redis (~2ms) ← Hit
    ↓
回填 L1
    ↓
后续请求全部命中 L1
```

**性能**:
- L1 命中: ~1μs
- L2 命中: ~1-2ms
- 持久化: ✅ (L2)
- 分布式: ✅ (L2 Redis)
- 命中率: >99% (稳定后)

---

## 配置示例

### Docker Compose 示例

#### 示例 1: 智能分层 + File L2

```yaml
version: '3.8'

services:
  openresty-waf:
    image: ghcr.io/tekintian/openresty:waf-v3.0
    container_name: openresty-waf
    ports:
      - "80:80"
      - "443:443"
    volumes:
      - ./data:/opt/mypanel/mypanel/runtime
    environment:
      - MYPANEL_RUNTIME_DIR=/opt/mypanel
    restart: unless-stopped
```

**MyPanel 配置**:
```yaml
cacheType: smart
smartL2Backend: file
fileCacheDir: "/opt/mypanel/mypanel/runtime/waf/cache"
```

---

#### 示例 2: 智能分层 + Redis L2

```yaml
version: '3.8'

services:
  redis:
    image: redis:7-alpine
    container_name: waf-redis
    command: redis-server --requirepass your-password
    volumes:
      - redis-data:/data
    restart: unless-stopped

  openresty-waf:
    image: ghcr.io/tekintian/openresty:waf-v3.0
    container_name: openresty-waf
    ports:
      - "80:80"
      - "443:443"
    environment:
      - MYPANEL_RUNTIME_DIR=/opt/mypanel
    depends_on:
      - redis
    restart: unless-stopped

volumes:
  redis-data:
```

**MyPanel 配置**:
```yaml
cacheType: smart
smartL2Backend: redis
redisHost: "waf-redis"
redisPort: 6379
redisPassword: "your-password"
```

---

#### 示例 3: 多节点集群

```yaml
version: '3.8'

services:
  redis:
    image: redis:7-alpine
    container_name: waf-redis
    command: redis-server --requirepass cluster-password
    volumes:
      - redis-data:/data
    networks:
      - waf-network
    restart: unless-stopped

  openresty-node1:
    image: ghcr.io/tekintian/openresty:waf-v3.0
    environment:
      - MYPANEL_RUNTIME_DIR=/opt/mypanel
    depends_on:
      - redis
    networks:
      - waf-network
    restart: unless-stopped

  openresty-node2:
    image: ghcr.io/tekintian/openresty:waf-v3.0
    environment:
      - MYPANEL_RUNTIME_DIR=/opt/mypanel
    depends_on:
      - redis
    networks:
      - waf-network
    restart: unless-stopped

networks:
  waf-network:
    driver: bridge

volumes:
  redis-data:
```

**所有节点配置相同**:
```yaml
cacheType: smart
smartL2Backend: redis
redisHost: "waf-redis"
redisPort: 6379
redisPassword: "cluster-password"
```

---

## 监控与告警

### Prometheus 指标

WAF v3.0 暴露以下 Prometheus 指标：

```
GET http://localhost:8081/waf/metrics
```

**返回示例**:
```prometheus
# HELP waf_cache_type Current cache backend type
# TYPE waf_cache_type gauge
waf_cache_type{type="smart"} 1
waf_cache_type{type="shared_dict"} 0

# HELP waf_l1_hits Total L1 cache hits
# TYPE waf_l1_hits counter
waf_l1_hits 15234

# HELP waf_l2_hits Total L2 cache hits
# TYPE waf_l2_hits counter
waf_l2_hits 42

# HELP waf_cache_misses Total cache misses
# TYPE waf_cache_misses counter
waf_cache_misses 8

# HELP waf_cache_errors Total cache errors
# TYPE waf_cache_errors counter
waf_cache_errors 0

# HELP waf_cache_hit_rate Cache hit rate percentage
# TYPE waf_cache_hit_rate gauge
waf_cache_hit_rate 99.92

# HELP waf_shared_dict_used_bytes Shared dict memory used in bytes
# TYPE waf_shared_dict_used_bytes gauge
waf_shared_dict_used_bytes 1048576

# HELP waf_shared_dict_capacity_bytes Shared dict total capacity in bytes
# TYPE waf_shared_dict_capacity_bytes gauge
waf_shared_dict_capacity_bytes 5242880

# HELP waf_shared_dict_usage_percent Shared dict usage percentage
# TYPE waf_shared_dict_usage_percent gauge
waf_shared_dict_usage_percent 20.00

# HELP waf_uptime_seconds OpenResty uptime in seconds
# TYPE waf_uptime_seconds counter
waf_uptime_seconds 86400
```

---

### Grafana 仪表板

导入以下 JSON 到 Grafana：

```json
{
  "dashboard": {
    "title": "WAF Smart Hybrid Cache",
    "panels": [
      {
        "title": "Cache Hit Rate",
        "type": "gauge",
        "targets": [
          {
            "expr": "waf_cache_hit_rate"
          }
        ]
      },
      {
        "title": "L1 vs L2 Hits",
        "type": "graph",
        "targets": [
          {
            "expr": "rate(waf_l1_hits[5m])",
            "legendFormat": "L1 Hits"
          },
          {
            "expr": "rate(waf_l2_hits[5m])",
            "legendFormat": "L2 Hits"
          }
        ]
      },
      {
        "title": "Shared Dict Usage",
        "type": "graph",
        "targets": [
          {
            "expr": "waf_shared_dict_usage_percent"
          }
        ]
      }
    ]
  }
}
```

---

### 告警规则

```yaml
groups:
  - name: waf_cache_alerts
    rules:
      - alert: WAFCacheHitRateLow
        expr: waf_cache_hit_rate < 90
        for: 5m
        labels:
          severity: warning
        annotations:
          summary: "WAF cache hit rate is low"
          description: "Hit rate is {{ $value }}%, expected > 90%"

      - alert: WAFSharedDictUsageHigh
        expr: waf_shared_dict_usage_percent > 80
        for: 5m
        labels:
          severity: warning
        annotations:
          summary: "WAF shared dict usage is high"
          description: "Usage is {{ $value }}%, consider increasing capacity"

      - alert: WAFCacheErrors
        expr: increase(waf_cache_errors[5m]) > 0
        for: 1m
        labels:
          severity: critical
        annotations:
          summary: "WAF cache errors detected"
          description: "{{ $value }} errors in the last 5 minutes"
```

---

## 故障排查

### 问题 1: 配置未生效

**症状**: 修改配置后，WAF 行为未改变

**排查步骤**:
```bash
# 1. 检查配置文件
cat /opt/mypanel/mypanel/runtime/waf/cache_config.lua

# 2. 检查健康状态
curl http://localhost:8081/waf/health | jq

# 3. 查看日志
docker logs openresty-waf | grep WAF

# 4. 重启 OpenResty
docker restart openresty-waf
```

---

### 问题 2: 性能下降

**症状**: 响应时间增加

**排查步骤**:
```bash
# 1. 检查缓存命中率
curl http://localhost:8081/waf/metrics | grep hit_rate

# 正常: > 95%
# 异常: < 90% → 检查 L2 后端

# 2. 检查 shared_dict 使用率
curl http://localhost:8081/waf/metrics | grep usage_percent

# 正常: < 80%
# 异常: > 80% → 考虑扩容

# 3. 检查错误数
curl http://localhost:8081/waf/metrics | grep errors

# 正常: 0
# 异常: > 0 → 查看日志
```

---

### 问题 3: Redis 连接失败

**症状**: 智能分层模式下，L2 Redis 无法连接

**排查步骤**:
```bash
# 1. 测试 Redis 连通性
docker exec -it openresty-waf redis-cli -h waf-redis -a your-password ping

# 预期: PONG

# 2. 检查 Redis 日志
docker logs waf-redis

# 3. 检查网络
docker network inspect waf-network

# 4. 切换为 File L2（临时方案）
# 在 MyPanel 中修改 smartL2Backend 为 file
```

---

### 问题 4: 文件权限错误

**症状**: `permission denied` 写入缓存文件

**排查步骤**:
```bash
# 1. 检查目录权限
ls -la /opt/mypanel/mypanel/runtime/waf/cache

# 2. 修复权限
docker exec -it openresty-waf chown -R nginx:nginx /opt/mypanel/mypanel/runtime/waf

# 3. 确保目录存在
docker exec -it openresty-waf mkdir -p /opt/mypanel/mypanel/runtime/waf/cache
```

---

## 升级指南

### 从 v2.x 升级到 v3.0

#### 步骤 1: 备份现有配置

```bash
# 备份数据库
mysqldump -u root -p mypanel > backup_v2.sql

# 备份配置文件
cp -r /opt/mypanel/mypanel/runtime/waf /opt/mypanel/mypanel/runtime/waf.bak
```

#### 步骤 2: 更新镜像

```bash
docker pull mypanel/openresty:waf-v3.0
docker stop openresty-waf
docker rm openresty-waf
```

#### 步骤 3: 启动新版本

```bash
docker run -d \
  --name openresty-waf \
  -p 80:80 \
  -p 443:443 \
  -v ./data:/opt/mypanel/mypanel/runtime \
  mypanel/openresty:waf-v3.0
```

#### 步骤 4: 验证

```bash
# 检查版本
curl http://localhost:8081/waf/health | jq

# 检查指标
curl http://localhost:8081/waf/metrics | head -20

# 运行集成测试
docker exec -it openresty-waf resty /usr/local/openresty/nginx/conf/waf/tests/test_smart_hybrid_cache.lua
```

#### 步骤 5: 迁移配置（可选）

如果需要从纯模式迁移到智能分层：

1. 登录 MyPanel
2. 进入 **网站 → WAF 缓存配置**
3. 将缓存类型从 `shared_dict` 改为 `smart`
4. 选择 L2 后端（file 或 redis）
5. 点击 **保存并同步**

---

## 最佳实践

### 1. 选择合适的缓存类型

| 场景 | 推荐类型 | 理由 |
|------|---------|------|
| 开发环境 | shared_dict | 简单快速 |
| 生产单节点 (<100 站点) | smart + File | 持久化，无依赖 |
| 生产单节点 (>100 站点) | smart + Redis | 更好的性能 |
| 多节点集群 | smart + Redis | 配置同步 |
| 高可用要求 | smart + Redis Sentinel | 故障转移 |

---

### 2. 调整 shared_dict 大小

```nginx
# nginx.conf
lua_shared_dict waf_cache 5m;   # <100 站点
lua_shared_dict waf_cache 20m;  # 100-500 站点
lua_shared_dict waf_cache 50m;  # >500 站点
```

**监控建议**:
- 保持使用率 < 80%
- 如果持续 > 80%，考虑扩容

---

### 3. 定期清理缓存

```bash
# 清除特定站点缓存
curl "http://localhost:8081/waf/config/clear?site_id=example_com"

# 清除所有缓存（谨慎使用）
docker exec -it openresty-waf rm -rf /opt/mypanel/mypanel/runtime/waf/cache/*
```

---

### 4. 监控关键指标

**每日检查**:
- ✅ 缓存命中率 > 95%
- ✅ shared_dict 使用率 < 80%
- ✅ 错误数 = 0

**每周检查**:
- ✅ L2 后端健康状态
- ✅ 磁盘空间（File 模式）
- ✅ Redis 内存使用（Redis 模式）

---

### 5. 安全建议

- ✅ 定期轮换 Redis 密码
- ✅ 限制 WAF 管理 API 访问（仅本地）
- ✅ 监控异常拦截率（可能是攻击或误报）
- ✅ 备份配置文件（如果使用 File 后端）

---

## 附录

### A. 环境变量参考

| 变量名 | 用途 | 默认值 |
|--------|------|--------|
| `MYPANEL_RUNTIME_DIR` | 运行时根目录 | `/opt/mypanel` |
| `BASE_DIR` | 备用运行时目录 | `/opt/mypanel` |
| `WAF_CACHE_CONFIG_PATH` | 配置文件路径 | 自动生成 |

---

### B. 端口参考

| 端口 | 用途 | 访问范围 |
|------|------|---------|
| 80 | HTTP | 公开 |
| 443 | HTTPS | 公开 |
| 8081 | WAF 管理 API | 仅本地 (127.0.0.1) |

---

### C. 文件结构

```
/opt/mypanel/mypanel/runtime/
└── waf/
    ├── cache_config.lua          # 自动生成的配置文件
    ├── cache/                    # File 缓存目录
    │   └── *.cache               # 缓存文件
    └── tests/
        └── test_smart_hybrid_cache.lua  # 集成测试
```

---

### D. 相关文档

- [智能分层架构设计](./WAF_CACHE_TYPE_SMART_HYBRID_DESIGN.md)
- [完整实施报告](./WAF_SMART_HYBRID_IMPLEMENTATION_COMPLETE.md)
- [优化对比分析](./WAF_HYBRID_CACHE_OPTIMIZATION_COMPARISON.md)
- [快速参考](./WAF_QUICK_REFERENCE.md)

---

**文档版本**: v3.0.0
**最后更新**: 2026-04-17
**维护者**: MyPanel Team
