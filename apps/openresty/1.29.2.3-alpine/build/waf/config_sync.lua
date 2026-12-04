local cjson = require "cjson"
local cache_adapter = require "waf.lib.cache_adapter"

local _M = {}

-- 获取缓存适配器实例（惰性初始化）
local waf_cache = nil
local function get_cache()
    if not waf_cache then
        waf_cache = cache_adapter.create_cache()
    end
    return waf_cache
end

-- 处理配置同步请求
function _M.sync_config()
    -- 该端口只发布到宿主机回环(127.0.0.1)，不对外暴露，
    -- 因此不再按来源 IP 段限制（Docker 端口映射后 remote_addr 为网关地址，网段不固定）

    -- 读取请求体
    ngx.req.read_body()
    local body = ngx.req.get_body_data()
    if not body then
        ngx.status = 400
        ngx.say("Missing request body")
        return
    end

    -- 解析 JSON
    local data, err = cjson.decode(body)
    if not data then
        ngx.status = 400
        ngx.say("Invalid JSON: " .. tostring(err))
        return
    end

    local site_id = data.site_id
    local config = data.config

    if not site_id or not config then
        ngx.status = 400
        ngx.say("Missing site_id or config")
        return
    end

    -- 存储到缓存后端（支持持久化）
    local cache = get_cache()
    local cache_key = "config:" .. site_id
    cache:set(cache_key, cjson.encode(config), 3600) -- 1小时过期

    -- 版本号自增：通知所有 worker 失效进程内缓存
    local dict = ngx.shared.waf_cache
    if dict then
        dict:incr("ver:" .. site_id, 1, 0)
    end

    -- 如果配置中包含黑名单，也存储（使用 shared_dict 保持高性能）
    if config.blacklists then
        for _, ip in ipairs(config.blacklists) do
            local blacklist_key = "blacklist:" .. site_id .. ":" .. ip
            ngx.shared.waf_cache:set(blacklist_key, "1", 3600)
        end
    end

    -- 多类型黑名单(ua/url/cookie/header/args/ip_range)
    if config.blacklist_rules then
        for _, rule in ipairs(config.blacklist_rules) do
            local rule_key = "blacklist_rule:" .. site_id .. ":" .. rule.type .. ":" .. rule.address
            ngx.shared.waf_cache:set(rule_key, "1", 3600)
        end
    end

    -- 如果配置中包含白名单，可以存储用于后续优化
    if config.whitelists then
        for _, ip in ipairs(config.whitelists) do
            local whitelist_key = "whitelist:" .. site_id .. ":" .. ip
            ngx.shared.waf_cache:set(whitelist_key, "1", 3600)
        end
    end

    ngx.status = 200
    ngx.say("Config synced successfully")
end

-- 清除站点缓存
function _M.clear_cache()
    local site_id = ngx.var.arg_site_id
    if not site_id then
        ngx.status = 400
        ngx.say("Missing site_id parameter")
        return
    end

    -- 清除配置缓存（使用 cache_adapter）
    local cache = get_cache()
    cache:delete("config:" .. site_id)

    -- 版本号自增：通知所有 worker 失效进程内缓存
    local dict = ngx.shared.waf_cache
    if dict then
        dict:incr("ver:" .. site_id, 1, 0)
    end

    -- 清除黑白名单缓存（使用 shared_dict）
    local keys = ngx.shared.waf_cache:get_keys(1000)
    local blacklist_prefix = "blacklist:" .. site_id .. ":"
    local whitelist_prefix = "whitelist:" .. site_id .. ":"
    local blacklist_rule_prefix = "blacklist_rule:" .. site_id .. ":"

    for _, key in ipairs(keys) do
        if string.find(key, "^" .. blacklist_prefix) or
           string.find(key, "^" .. whitelist_prefix) or
           string.find(key, "^" .. blacklist_rule_prefix) then
            ngx.shared.waf_cache:delete(key)
        end
    end

    ngx.status = 200
    ngx.say("Cache cleared successfully")
end

return _M
