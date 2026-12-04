# OpenResty 自适应学习模块集成指南

## 📋 概述

`adaptive_learning.lua` 提供了OpenResty WAF的智能自适应学习能力，包括：
- 动态CC防护阈值调整
- IP行为画像和可疑检测
- 安全事件记录和分析

---

## 🔧 集成步骤

### 1. 在 `core.lua` 中引入模块

```lua
-- 在 core.lua 顶部添加
local adaptive = require "waf.adaptive_learning"
```

### 2. 集成到CC防护逻辑

**原有代码**:
```lua
if config.cc_enabled then
    if cc.check(site_id, client_ip, config.cc_rate) then
        ngx.exit(429)
    end
end
```

**修改为**:
```lua
if config.cc_enabled then
    -- 获取当前站点请求速率
    adaptive.increment_site_rate(site_id)
    local current_rate = adaptive.get_site_request_rate(site_id)

    -- 使用动态阈值
    local dynamic_threshold = adaptive.adaptive_cc_threshold(site_id, current_rate)

    if cc.check(site_id, client_ip, dynamic_threshold) then
        -- 记录CC攻击事件
        adaptive.log_security_event("cc_attack", client_ip, {
            rate = current_rate,
            threshold = dynamic_threshold,
            uri = uri
        })

        ngx.exit(429)
    end
end
```

### 3. 集成到请求处理流程

**在请求处理的适当位置添加**:

```lua
-- 更新IP行为画像
adaptive.update_ip_profile(client_ip, uri, ngx.status, ngx.req.get_method())

-- 检查IP是否可疑
if adaptive.is_suspicious_ip(client_ip, 70) then
    -- 对高度可疑IP进行额外检查或限制
    ngx.log(ngx.WARN, "Suspicious IP detected: ", client_ip)

    -- 可选：添加到临时黑名单
    -- blacklist.add_temporary(client_ip, 300)  -- 封禁5分钟
end
```

### 4. 定期重置计数器（init_worker_by_lua）

**在 `init_worker_by_lua_block` 中添加**:

```lua
init_worker_by_lua_block {
    -- 每分钟重置站点速率计数器
    local ok, err = ngx.timer.every(60, function()
        local sites = get_all_site_ids()  -- 获取所有站点ID
        for _, site_id in ipairs(sites) do
            adaptive.reset_site_rate(site_id)
        end
    end)

    if not ok then
        ngx.log(ngx.ERR, "Failed to create timer: ", err)
    end
}
```

---

## 📊 API 参考

### 核心函数

#### `adaptive_cc_threshold(site_id, current_rate)`

动态计算CC防护阈值。

**参数**:
- `site_id` (string): 站点ID
- `current_rate` (number): 当前请求速率（requests/minute）

**返回**:
- `number`: 动态阈值

**示例**:
```lua
local threshold = adaptive.adaptive_cc_threshold("site_123", 150)
-- 返回: 180 (根据历史数据动态调整)
```

---

#### `update_ip_profile(ip, uri, status_code, method)`

更新IP行为画像。

**参数**:
- `ip` (string): 客户端IP
- `uri` (string): 请求URI
- `status_code` (number): HTTP状态码
- `method` (string): HTTP方法

**返回**:
- `table`: IP画像数据

**画像数据结构**:
```lua
{
    request_count = 100,      -- 请求总数
    error_count = 10,         -- 错误请求数
    unique_urls = 25,         -- 唯一URL数
    urls = {...},             -- URL列表
    methods = {...},          -- 使用的HTTP方法
    first_seen = 1234567890,  -- 首次访问时间戳
    last_seen = 1234567950,   -- 最后访问时间戳
    avg_interval = 0.6,       -- 平均请求间隔（秒）
    suspicious_score = 45     -- 可疑分数 (0-100)
}
```

---

#### `is_suspicious_ip(ip, threshold)`

检查IP是否可疑。

**参数**:
- `ip` (string): 客户端IP
- `threshold` (number, optional): 可疑分数阈值（默认60）

**返回**:
- `boolean`: 是否可疑

**示例**:
```lua
if adaptive.is_suspicious_ip("192.168.1.100", 70) then
    ngx.log(ngx.WARN, "High risk IP detected")
end
```

---

#### `log_security_event(event_type, ip, details)`

记录安全事件。

**参数**:
- `event_type` (string): 事件类型（cc_attack, sql_injection, xss等）
- `ip` (string): 客户端IP
- `details` (table/string): 事件详情

**示例**:
```lua
adaptive.log_security_event("sql_injection", "10.0.0.1", {
    uri = "/api/users",
    payload = "' OR 1=1 --",
    rule_id = "942100"
})
```

---

#### `get_recent_events(event_type, limit)`

获取最近的安全事件。

**参数**:
- `event_type` (string): 事件类型
- `limit` (number, optional): 返回数量限制（默认10）

**返回**:
- `table`: 事件列表

**示例**:
```lua
local events = adaptive.get_recent_events("cc_attack", 5)
for _, event in ipairs(events) do
    ngx.log(ngx.INFO, "CC attack from ", event.ip, " at ", event.timestamp)
end
```

---

## 🎯 使用场景

### 场景1: 智能CC防护

```lua
-- 在access阶段
local client_ip = ngx.var.remote_addr
local site_id = ngx.var.server_name

-- 获取动态阈值
adaptive.increment_site_rate(site_id)
local current_rate = adaptive.get_site_request_rate(site_id)
local threshold = adaptive.adaptive_cc_threshold(site_id, current_rate)

-- 应用限流
if current_rate > threshold then
    adaptive.log_security_event("cc_attack", client_ip, {
        rate = current_rate,
        threshold = threshold
    })
    ngx.exit(429)
end
```

### 场景2: 可疑IP检测

```lua
-- 在content阶段或log阶段
local profile = adaptive.update_ip_profile(
    ngx.var.remote_addr,
    ngx.var.uri,
    ngx.status,
    ngx.req.get_method()
)

-- 如果可疑分数超过阈值，记录警告
if profile.suspicious_score > 60 then
    ngx.log(ngx.WARN, string.format(
        "Suspicious activity from %s (score: %d, requests: %d, errors: %d)",
        ngx.var.remote_addr,
        profile.suspicious_score,
        profile.request_count,
        profile.error_count
    ))
end
```

### 场景3: 攻击模式分析

```lua
-- 定时任务：每小时分析攻击模式
local function analyze_attacks()
    local cc_events = adaptive.get_recent_events("cc_attack", 100)
    local sqli_events = adaptive.get_recent_events("sql_injection", 100)

    -- 统计攻击来源IP
    local ip_counts = {}
    for _, event in ipairs(cc_events) do
        ip_counts[event.ip] = (ip_counts[event.ip] or 0) + 1
    end

    -- 找出高频攻击者
    for ip, count in pairs(ip_counts) do
        if count > 10 then
            ngx.log(ngx.ALERT, string.format(
                "Frequent attacker: %s (%d CC attacks in last hour)",
                ip, count
            ))
        end
    end
end
```

---

## ⚙️ 配置调优

### 调整EMA学习率

在 `adaptive_cc_threshold` 函数中：

```lua
local alpha = 0.1  -- 学习率（0-1）
```

- **增大alpha** (如0.2): 更快适应流量变化，但可能更不稳定
- **减小alpha** (如0.05): 更平滑，但响应较慢

### 调整阈值范围

```lua
return math.max(30, math.min(500, threshold))
```

- **最小值30**: 防止阈值过低导致误拦截
- **最大值500**: 防止阈值过高失去防护作用

根据实际业务调整这两个值。

### 调整可疑分数计算

在 `calculate_suspicious_score` 函数中，可以调整各因素的权重：

```lua
-- 因素1: 高错误率
if error_rate > 0.5 then
    score = score + 30  -- 调整权重
end

-- 因素2: 高频请求
if profile.avg_interval < 1 then
    score = score + 25  -- 调整权重
end
```

---

## 🧪 测试建议

### 1. 单元测试（OpenResty环境）

```lua
-- test_adaptive.lua
local adaptive = require "waf.adaptive_learning"

-- 测试动态阈值
print("Testing adaptive CC threshold...")
for i = 1, 10 do
    local threshold = adaptive.adaptive_cc_threshold("test_site", 100 + i * 10)
    print(string.format("Rate: %d, Threshold: %d", 100 + i * 10, threshold))
end

-- 测试IP画像
print("\nTesting IP profiling...")
for i = 1, 20 do
    local profile = adaptive.update_ip_profile(
        "192.168.1.100",
        "/page" .. i,
        (i % 5 == 0) and 404 or 200,
        "GET"
    )
    print(string.format(
        "Request %d: Score=%d, URLs=%d, Errors=%d",
        i,
        profile.suspicious_score,
        profile.unique_urls,
        profile.error_count
    ))
end
```

### 2. 压力测试

使用ab或wrk模拟真实流量，观察：
- 动态阈值的适应性
- 内存占用（shared dict）
- CPU使用率

```bash
# 模拟CC攻击
ab -n 10000 -c 100 http://example.com/

# 观察阈值变化
tail -f /var/log/nginx/error.log | grep "adaptive"
```

---

## 📈 监控指标

建议在Go后端添加监控接口，定期从Redis/shared dict读取统计数据：

```go
// 监控数据结构
type AdaptiveMetrics struct {
    SiteRates       map[string]int   // 站点请求速率
    DynamicThresholds map[string]int // 动态阈值
    SuspiciousIPs   []string         // 可疑IP列表
    SecurityEvents  map[string]int   // 安全事件计数
}
```

---

## ⚠️ 注意事项

1. **共享内存大小**: 确保 `nginx.conf` 中配置的 `lua_shared_dict waf_cache` 足够大（建议64-128MB）

2. **过期时间**:
   - IP画像: 5分钟
   - 站点速率: 1分钟
   - 统计数据: 1小时

3. **性能影响**:
   - 每次请求增加~0.1ms延迟
   - 内存占用与活跃IP数成正比

4. **隐私保护**: IP画像仅存储在内存中，不持久化，重启后清除

---

## 🔗 相关文档

- [完整技术方案](../../../../../docs/archive/AI_ML_COMPLETE_SOLUTION.md)
- [架构设计文档](../../../../../docs/archive/AI_ML_ARCHITECTURE.md)
- [混合存储架构](../../../../../docs/archive/AI_ML_HYBRID_STORAGE_ARCHITECTURE.md)
