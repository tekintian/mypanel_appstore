-- adaptive_learning.lua
-- OpenResty WAF 自适应学习模块
-- 提供动态CC阈值调整和IP行为画像功能

local cjson = require "cjson"
local shared = ngx.shared.waf_cache

local _M = {}

-- 自适应CC防护阈值（指数移动平均算法）
-- @param site_id 站点ID
-- @param current_rate 当前请求速率（requests/minute）
-- @return 动态计算的CC阈值
function _M.adaptive_cc_threshold(site_id, current_rate)
    local cache_key = "cc_adaptive:" .. site_id

    -- 获取缓存的统计数据
    local data = shared:get(cache_key)
    if not data then
        -- 初始化统计数据
        local initial_stats = {
            baseline = 60,          -- 基线速率
            ema = 60,               -- 指数移动平均
            std_dev = 10,           -- 标准差
            sample_count = 0,       -- 样本数量
            last_update = ngx.time() -- 最后更新时间
        }
        shared:set(cache_key, cjson.encode(initial_stats), 3600)
        return 60  -- 返回默认阈值
    end

    local stats = cjson.decode(data)
    local now = ngx.time()

    -- 如果距离上次更新不足5分钟，返回当前阈值
    if now - stats.last_update < 300 then
        return math.floor(stats.ema + 2 * stats.std_dev)
    end

    -- 更新指数移动平均 (EMA)
    -- 学习率 alpha = 0.1（平滑因子）
    local alpha = 0.1
    stats.ema = alpha * current_rate + (1 - alpha) * stats.ema

    -- 更新标准差（用于检测异常波动）
    local diff = current_rate - stats.baseline
    stats.std_dev = math.sqrt(0.9 * stats.std_dev^2 + 0.1 * diff^2)

    -- 动态调整基线（缓慢适应长期趋势）
    stats.baseline = 0.05 * current_rate + 0.95 * stats.baseline
    stats.sample_count = stats.sample_count + 1
    stats.last_update = now

    -- 保存更新后的统计数据（1小时过期）
    shared:set(cache_key, cjson.encode(stats), 3600)

    -- 计算动态阈值：EMA + 2倍标准差（覆盖95%的正常流量）
    local threshold = math.floor(stats.ema + 2 * stats.std_dev)

    -- 限制阈值范围：30-500 requests/minute
    return math.max(30, math.min(500, threshold))
end

-- 更新IP行为画像
-- @param ip 客户端IP地址
-- @param uri 请求URI
-- @param status_code HTTP状态码
-- @param method HTTP方法
function _M.update_ip_profile(ip, uri, status_code, method)
    local profile_key = "ip_profile:" .. ip
    local window = 300  -- 5分钟窗口

    -- 获取现有画像
    local profile_data = shared:get(profile_key)
    local profile

    if not profile_data then
        -- 初始化新画像
        profile = {
            request_count = 1,
            error_count = (status_code >= 400) and 1 or 0,
            unique_urls = 1,
            urls = {[uri] = true},
            methods = {[method] = true},
            first_seen = ngx.time(),
            last_seen = ngx.time(),
            avg_interval = 0,
            suspicious_score = 0
        }
    else
        profile = cjson.decode(profile_data)

        -- 更新统计信息
        profile.request_count = profile.request_count + 1

        -- 统计错误请求
        if status_code >= 400 then
            profile.error_count = profile.error_count + 1
        end

        -- 跟踪唯一URL
        if not profile.urls[uri] then
            profile.urls[uri] = true
            profile.unique_urls = profile.unique_urls + 1
        end

        -- 跟踪HTTP方法
        profile.methods[method] = true

        -- 更新最后访问时间
        local now = ngx.time()
        local interval = now - profile.last_seen
        profile.last_seen = now

        -- 计算平均请求间隔
        if profile.request_count > 1 then
            profile.avg_interval = (profile.avg_interval * (profile.request_count - 1) + interval) / profile.request_count
        end

        -- 计算可疑分数（0-100）
        profile.suspicious_score = _M.calculate_suspicious_score(profile)
    end

    -- 保存画像（5分钟过期）
    shared:set(profile_key, cjson.encode(profile), window)

    return profile
end

-- 计算IP可疑分数
-- @param profile IP画像数据
-- @return 可疑分数 (0-100)
function _M.calculate_suspicious_score(profile)
    local score = 0

    -- 因素1: 高错误率 (>50% 错误请求)
    local error_rate = profile.error_count / profile.request_count
    if error_rate > 0.5 then
        score = score + 30
    elseif error_rate > 0.3 then
        score = score + 15
    end

    -- 因素2: 高频请求 (<1秒间隔)
    if profile.avg_interval > 0 and profile.avg_interval < 1 then
        score = score + 25
    elseif profile.avg_interval > 0 and profile.avg_interval < 2 then
        score = score + 10
    end

    -- 因素3: 扫描行为（访问大量不同URL）
    if profile.unique_urls > 50 then
        score = score + 25
    elseif profile.unique_urls > 20 then
        score = score + 10
    end

    -- 因素4: 使用多种HTTP方法（可能是探测）
    local method_count = 0
    for _ in pairs(profile.methods) do
        method_count = method_count + 1
    end
    if method_count > 4 then
        score = score + 20
    end

    -- 限制最高分数为100
    return math.min(100, score)
end

-- 获取IP画像
-- @param ip 客户端IP地址
-- @return IP画像数据或nil
function _M.get_ip_profile(ip)
    local profile_key = "ip_profile:" .. ip
    local profile_data = shared:get(profile_key)

    if not profile_data then
        return nil
    end

    return cjson.decode(profile_data)
end

-- 检查IP是否可疑
-- @param ip 客户端IP地址
-- @param threshold 可疑分数阈值（默认60）
-- @return boolean
function _M.is_suspicious_ip(ip, threshold)
    threshold = threshold or 60

    local profile = _M.get_ip_profile(ip)
    if not profile then
        return false
    end

    return profile.suspicious_score >= threshold
end

-- 获取站点实时请求速率
-- @param site_id 站点ID
-- @return 请求速率 (requests/minute)
function _M.get_site_request_rate(site_id)
    local rate_key = "site_rate:" .. site_id
    local window = 60  -- 1分钟窗口

    -- 获取计数器
    local count = shared:get(rate_key)
    if not count then
        return 0
    end

    -- 转换为每分钟速率
    return tonumber(count) or 0
end

-- 增加站点请求计数
-- @param site_id 站点ID
function _M.increment_site_rate(site_id)
    local rate_key = "site_rate:" .. site_id
    local window = 60

    -- 原子递增
    local newval, err = shared:incr(rate_key, 1)
    if not newval then
        -- 如果键不存在，设置为1
        shared:set(rate_key, 1, window)
    end
end

-- 重置站点请求计数（每分钟调用）
-- @param site_id 站点ID
function _M.reset_site_rate(site_id)
    local rate_key = "site_rate:" .. site_id
    shared:set(rate_key, 0, 60)
end

-- 记录安全事件
-- @param event_type 事件类型（cc_attack, sql_injection, xss等）
-- @param ip 客户端IP
-- @param details 事件详情
function _M.log_security_event(event_type, ip, details)
    local event_key = "security_events:" .. event_type
    local window = 3600  -- 1小时窗口

    local event = {
        timestamp = ngx.time(),
        ip = ip,
        details = details or ""
    }

    -- 追加到事件列表
    local events_data = shared:get(event_key)
    local events = {}

    if events_data then
        events = cjson.decode(events_data)
    end

    table.insert(events, event)

    -- 限制事件数量（最多100条）
    if #events > 100 then
        table.remove(events, 1)
    end

    shared:set(event_key, cjson.encode(events), window)
end

-- 获取最近的安全事件
-- @param event_type 事件类型
-- @param limit 返回数量限制
-- @return 事件列表
function _M.get_recent_events(event_type, limit)
    limit = limit or 10

    local event_key = "security_events:" .. event_type
    local events_data = shared:get(event_key)

    if not events_data then
        return {}
    end

    local events = cjson.decode(events_data)

    -- 返回最近的limit条
    local result = {}
    local start_idx = math.max(1, #events - limit + 1)

    for i = start_idx, #events do
        table.insert(result, events[i])
    end

    return result
end

return _M
