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

-- 检查 IP 是否在黑名单中
function _M.is_blacklisted(site_id, client_ip)
    local key = string.format("blacklist:%s:%s", site_id, client_ip)

    -- 先查精确 IP（shared_dict 高性能命中）
    local dict = ngx.shared.waf_cache
    if dict then
        local cached = dict:get(key)
        if cached then
            return cached == "1"
        end

        -- 再扫 ip_range 条目(前缀 blacklist_rule:site_id:ip_range:)
        local prefix = "blacklist_rule:" .. site_id .. ":ip_range:"
        local keys = dict:get_keys(2048)
        for _, k in ipairs(keys) do
            if string.sub(k, 1, #prefix) == prefix then
                local cidr = string.sub(k, #prefix + 1)
                if cidr and ip_in_cidr(client_ip, cidr) then
                    return true
                end
            end
        end
    end

    -- 再查持久化缓存（File/Redis）
    local cache = get_cache()
    local persisted = cache:get(key)
    if persisted then
        if dict then dict:set(key, persisted, 3600) end
        return persisted == "1"
    end

    return false
end

-- 检查 IP 是否在白名单中
function _M.is_whitelisted(site_id, client_ip)
    local key = string.format("whitelist:%s:%s", site_id, client_ip)

    -- 先查精确 IP（shared_dict 高性能命中）
    local dict = ngx.shared.waf_cache
    if dict then
        local cached = dict:get(key)
        if cached then
            return cached == "1"
        end
        -- 再扫 ip_range CIDR 白名单
        if ip_in_whitelist_range(site_id, client_ip) then
            return true
        end
    end

    -- 再查持久化缓存（File/Redis）
    local cache = get_cache()
    local persisted = cache:get(key)
    if persisted then
        if dict then dict:set(key, persisted, 3600) end
        return persisted == "1"
    end

    return false
end

-- 添加 IP 到黑名单 (通常由 Go 后端调用 API 触发)
function _M.add_blacklist(site_id, client_ip)
    local key = string.format("blacklist:%s:%s", site_id, client_ip)

    -- 同时写入 shared_dict 和持久化缓存
    ngx.shared.waf_cache:set(key, "1")
    local cache = get_cache()
    cache:set(key, "1", 86400) -- 24小时过期
end

-- 移除 IP 黑名单
function _M.remove_blacklist(site_id, client_ip)
    local key = string.format("blacklist:%s:%s", site_id, client_ip)

    -- 同时删除 shared_dict 和持久化缓存
    ngx.shared.waf_cache:delete(key)
    local cache = get_cache()
    cache:delete(key)
end

-- 添加 IP 到白名单
function _M.add_whitelist(site_id, client_ip)
    local key = string.format("whitelist:%s:%s", site_id, client_ip)

    -- 同时写入 shared_dict 和持久化缓存
    ngx.shared.waf_cache:set(key, "1")
    local cache = get_cache()
    cache:set(key, "1", 86400) -- 24小时过期
end

-- 移除 IP 白名单
function _M.remove_whitelist(site_id, client_ip)
    local key = string.format("whitelist:%s:%s", site_id, client_ip)

    -- 同时删除 shared_dict 和持久化缓存
    ngx.shared.waf_cache:delete(key)
    local cache = get_cache()
    cache:delete(key)
end

-- 检查 IP 是否在 CIDR 范围内
local function ip_in_cidr(ip, cidr)
    local ip_octets = {}
    for octet in string.gmatch(ip, "%d+") do
        table.insert(ip_octets, tonumber(octet))
    end
    if #ip_octets ~= 4 then return false end

    local cidr_ip, prefix = string.match(cidr, "^([%d%.]+)/(%d+)$")
    if not cidr_ip then return false end
    prefix = tonumber(prefix)

    local cidr_octets = {}
    for octet in string.gmatch(cidr_ip, "%d+") do
        table.insert(cidr_octets, tonumber(octet))
    end
    if #cidr_octets ~= 4 then return false end

    local ip_num = (ip_octets[1] << 24) + (ip_octets[2] << 16) + (ip_octets[3] << 8) + ip_octets[4]
    local cidr_num = (cidr_octets[1] << 24) + (cidr_octets[2] << 16) + (cidr_octets[3] << 8) + cidr_octets[4]
    local mask = prefix == 0 and 0 or (~0 << (32 - prefix)) & 0xFFFFFFFF

    return (ip_num & mask) == (cidr_num & mask)
end

-- 多类型黑名单规则匹配: 从请求上下文取值, 精确匹配 + 正则匹配
local function match_blacklist_rule(rule_type, rule_address)
    local target = nil
    if rule_type == "ua" or rule_type == "user_agent" then
        target = ngx.var.http_user_agent or ""
    elseif rule_type == "url" or rule_type == "uri" then
        target = ngx.var.request_uri or ngx.var.uri or ""
    elseif rule_type == "cookie" then
        target = ngx.var.http_cookie or ""
    elseif rule_type == "header" then
        target = ngx.var.http_user_agent or ""
    elseif rule_type == "args" then
        target = ngx.var.args or ""
    elseif rule_type == "ip_range" then
        local client_ip = ngx.var.remote_addr
        if client_ip and rule_address then
            return ip_in_cidr(client_ip, rule_address), client_ip
        end
        return false, nil
    end

    if not target or target == "" or not rule_address then
        return false, nil
    end

    -- 规则地址以 ^ $ . * + ? [ ] ( ) { } | \ 之一开头或包含时, 视为正则
    local is_regex = rule_address:match('[%.%*%+%?%[%]%(%)%{%}%|%^%$%\]') ~= nil

    if is_regex then
        local ok, found = pcall(ngx.re.find, target, rule_address, "jo")
        if ok and found then
            return true, target
        end
    else
        if target == rule_address then
            return true, target
        end
        -- 不区分大小写包含匹配
        local lower_target = string.lower(target)
        local lower_rule = string.lower(rule_address)
        if string.find(lower_target, lower_rule, 1, true) then
            return true, target
        end
    end

    return false, nil
end

-- check_blacklist_rules 遍历站点多类型黑名单规则, 返回首个命中的规则信息
-- 返回值: (hit bool, rule_type string, rule_address string, matched_value string)
function _M.check_blacklist_rules(site_id)
    local dict = ngx.shared.waf_cache
    if not dict then return false end

    local prefix = "blacklist_rule:" .. site_id .. ":"
    local keys = dict:get_keys(2048)
    if not keys then return false end

    for _, key in ipairs(keys) do
        if string.sub(key, 1, #prefix) == prefix then
            local remainder = string.sub(key, #prefix + 1)
            local rule_type, rule_address = string.match(remainder, "^([^:]+):(.*)$")
            if rule_type and rule_address then
                local hit, matched = match_blacklist_rule(rule_type, rule_address)
                if hit then
                    return true, rule_type, rule_address, matched
                end
            end
        end
    end

    return false
end

-- 检查 IP 是否在 CIDR 白名单中
local function ip_in_whitelist_range(site_id, client_ip)
    local dict = ngx.shared.waf_cache
    if not dict or not client_ip then return false end

    local prefix = "whitelist:" .. site_id .. ":"
    local keys = dict:get_keys(1024)
    if not keys then return false end

    for _, key in ipairs(keys) do
        if string.sub(key, 1, #prefix) == prefix then
            local addr = string.sub(key, #prefix + 1)
            if string.find(addr, "/", 1, true) then
                if ip_in_cidr(client_ip, addr) then
                    return true
                end
            end
        end
    end
    return false
end

return _M
