local cjson = require "cjson"
local _M = {}

-- 从环境变量读取配置（支持默认值）
local function get_env_int(name, default)
    local val = os.getenv(name)
    if val == nil or val == "" then
        return default
    end
    return tonumber(val) or default
end

function _M.check(site_id, client_ip, limit)
    local key = string.format("cc:%s:%s", site_id, client_ip)
    local now = ngx.now()
    local window = get_env_int("WAF_CC_WINDOW", 60) -- 默认60秒窗口

    -- 检查是否已被封禁
    local ban_key = string.format("ban:%s:%s", site_id, client_ip)
    if ngx.shared.waf_cache:get(ban_key) then
        return true -- 仍在封禁期
    end

    -- 使用滑动窗口算法
    local data = ngx.shared.waf_cache:get(key)
    if not data then
        ngx.shared.waf_cache:set(key, cjson.encode({count=1, start=now}), window)
        return false
    end

    local info = cjson.decode(data)
    local elapsed = now - info.start

    if elapsed > window then
        -- 窗口过期，重置
        ngx.shared.waf_cache:set(key, cjson.encode({count=1, start=now}), window)
        return false
    end

    if info.count >= limit then
        -- 触发限流，设置封禁标记（可配置时长）
        local ban_duration = get_env_int("WAF_CC_BAN_DURATION", 300) -- 默认5分钟
        ngx.shared.waf_cache:set(ban_key, "1", ban_duration)
        return true
    end

    info.count = info.count + 1
    ngx.shared.waf_cache:set(key, cjson.encode(info), window - elapsed)
    return false
end

return _M
