local rules = require "waf.rules"
local cc = require "waf.cc_protection"
local ip_manager = require "waf.ip_manager"
local adaptive = require "waf.adaptive_learning"
local cache_adapter = require "waf.lib.cache_adapter"
local cjson = require "cjson"

local _M = {}

-- 配置缓存（进程内 L1），通过 shared_dict 中的版本号实现跨进程失效
local config_cache = {}
local waf_cache = nil  -- Cache adapter instance (lazy init)

-- 获取缓存适配器实例（惰性初始化）
local function get_cache_adapter()
    if not waf_cache then
        waf_cache = cache_adapter.create_cache()
    end
    return waf_cache
end

-- 静态资源快速放行（惰性初始化）
local static_pattern = nil

-- 从环境变量读取额外静态扩展名（支持逗号或竖线分隔）
local function get_extra_static_exts()
    local extra = os.getenv("WAF_STATIC_EXTRA_EXTS")
    if not extra or extra == "" then
        return ""  -- 无额外扩展名
    end

    -- 将逗号分隔转换为竖线分隔（正则 OR 操作符）
    -- 例如: "mp4,avi,mov" -> "mp4|avi|mov"
    return string.gsub(extra, ",", "|")
end

local function get_static_pattern()
    if not static_pattern then
        if ngx and ngx.re and ngx.re.match then
            -- 基础扩展名
            local base_exts = "css|js|jpg|jpeg|png|gif|ico|svg|woff|woff2|pdf|doc|xls"

            -- 获取额外扩展名
            local extra_exts = get_extra_static_exts()

            -- 组合正则表达式（字符串形式，配合 "j" 选项复用 nginx 正则缓存）
            if extra_exts ~= "" then
                static_pattern = "\\.(" .. base_exts .. "|" .. extra_exts .. ")$"
            else
                static_pattern = "\\.(" .. base_exts .. ")$"
            end
        else
            -- Fallback: 关闭静态资源快速放行
            static_pattern = false
        end
    end
    return static_pattern
end

-- 站点配置版本号（由 config_sync 在同步/清理时自增，用于跨 worker 失效）
local function get_config_version(site_id)
    local dict = ngx.shared.waf_cache
    if not dict then
        return 0
    end
    return dict:get("ver:" .. site_id) or 0
end

-- 从缓存后端获取站点配置（支持持久化）
local function get_site_config(site_id)
    local ver = get_config_version(site_id)
    local cached = config_cache[site_id]
    if cached and cached.ver == ver then
        return cached.config
    end

    -- 使用 cache_adapter 加载配置（支持 shared_dict/file/redis）
    local cache = get_cache_adapter()
    local data = cache:get("config:" .. site_id)

    if data then
        local ok, config = pcall(cjson.decode, data)
        if ok and config then
            config_cache[site_id] = {
                config = config,
                ver = ver
            }
            return config
        end
    end

    -- 从环境变量读取默认检测开关（支持 ${VAR:-default} 语法）
    local function get_env_bool(name, default)
        local val = os.getenv(name)
        if val == nil or val == "" then
            return default
        end
        return val == "true" or val == "1" or val == "yes"
    end

    -- 默认配置：禁用状态，避免影响未配置站点
    return {
        enabled = false,
        mode = "detection",
        cc_limit = 100,
        cc_enabled = get_env_bool("WAF_DEFAULT_CC_ENABLED", true),
        sqli_enabled = get_env_bool("WAF_DEFAULT_SQLI_ENABLED", true),
        xss_enabled = get_env_bool("WAF_DEFAULT_XSS_ENABLED", true),
        path_traversal_enabled = get_env_bool("WAF_DEFAULT_PATH_TRAVERSAL_ENABLED", true),
        cmd_injection_enabled = get_env_bool("WAF_DEFAULT_CMD_INJECTION_ENABLED", true),
        file_inclusion_enabled = get_env_bool("WAF_DEFAULT_FILE_INCLUSION_ENABLED", true),
        ua_check_enabled = get_env_bool("WAF_DEFAULT_UA_CHECK_ENABLED", true),
        adaptive_learning_enabled = get_env_bool("WAF_DEFAULT_ADAPTIVE_LEARNING_ENABLED", true),
        ip_profile_enabled = get_env_bool("WAF_DEFAULT_IP_PROFILE_ENABLED", true)
    }
end

-- 记录攻击日志
local function log_attack(site_id, client_ip, attack_type, uri)
    local log_data = cjson.encode({
        ts = ngx.time(),
        site = site_id,
        ip = client_ip,
        type = attack_type,
        uri = uri
    })
    ngx.log(ngx.WARN, "[WAF] ", log_data)

    -- 更新统计（使用 shared_dict 保持高性能）
    local stat_key = string.format("stat:%s:%s", site_id, os.date("%Y%m%d"))
    local stats = ngx.shared.waf_cache:get(stat_key)
    if stats then
        local data = cjson.decode(stats)
        data.blocked = (data.blocked or 0) + 1
        ngx.shared.waf_cache:set(stat_key, cjson.encode(data), 86400)
    else
        ngx.shared.waf_cache:set(stat_key, cjson.encode({total=1, blocked=1}), 86400)
    end
end

-- 拦截模式判定：面板 core 取值为 defense/monitor/bypass，
-- 兼容早期脚本使用的 blocking/detection
local function is_blocking_mode(mode)
    return mode == "blocking" or mode == "defense"
end

-- 站点标识解析：面板同步配置时以站点别名为 site_id，
-- 而站点别名通常就是主域名，因此依次尝试 waf_site_id 变量、原始 Host、Host 转下划线
local function resolve_site_config()
    local candidates = {}
    local override = ngx.var.waf_site_id
    if override and override ~= "" then
        table.insert(candidates, override)
    end
    local host = ngx.var.host or ""
    if host ~= "" then
        table.insert(candidates, host)
        table.insert(candidates, (host:gsub("%.", "_")))

        -- 逐级去掉最前面的标签作为回退候选：
        -- 面板按主域名保存 WAF 配置，访问子域名时需回退到主域名匹配
        local stripped = host
        while true do
            local next_host = stripped:match("^[^.]+%.(.+)$")
            if not next_host or next_host == "" then
                break
            end
            stripped = next_host
            table.insert(candidates, stripped)
        end
    end

    for _, id in ipairs(candidates) do
        local config = get_site_config(id)
        if config and config.enabled then
            return id, config
        end
    end
    return nil, nil
end

function _M.run()
    -- 错误保护：防止 WAF 错误导致服务中断
    local ok, err = pcall(function()
        -- 快速路径：静态资源直接放行
        local pattern = get_static_pattern()
        if pattern and ngx.re.match(ngx.var.uri, pattern, "jio") then
            return
        end

        local site_id, config = resolve_site_config()

        if not config or not config.enabled then
            return
        end

        -- bypass 模式：仅记录不检测，直接放行
        if config.mode == "bypass" then
            return
        end

        local client_ip = ngx.var.remote_addr
        local uri = ngx.var.request_uri

        -- 1. IP 黑名单检查
        if ip_manager.is_blacklisted(site_id, client_ip) then
            log_attack(site_id, client_ip, "blocked_ip", uri)
            ngx.header["X-WAF-Action"] = "blocked_ip"
            ngx.exit(403)
        end

        -- 1.5 多类型黑名单规则(ua/url/cookie/header/args/ip_range)
        local rule_hit, rule_type, rule_addr, matched_val = ip_manager.check_blacklist_rules(site_id)
        if rule_hit then
            log_attack(site_id, client_ip, "blocked_rule:" .. rule_type, uri)
            ngx.header["X-WAF-Action"] = "blocked_rule_" .. rule_type
            ngx.exit(403)
        end

        -- 2. CC 防护检查（带自适应学习）
        if config.cc_enabled and config.adaptive_learning_enabled then
            -- 更新站点请求速率统计
            adaptive.increment_site_rate(site_id)
            local current_rate = adaptive.get_site_request_rate(site_id)

            -- 使用动态阈值代替固定阈值
            local dynamic_threshold = adaptive.adaptive_cc_threshold(site_id, current_rate)

            if cc.check(site_id, client_ip, dynamic_threshold) then
                -- 记录CC攻击事件到自适应学习系统
                adaptive.log_security_event("cc_attack", client_ip, {
                    rate = current_rate,
                    threshold = dynamic_threshold,
                    uri = uri
                })

                log_attack(site_id, client_ip, "blocked_cc", uri)
                ngx.header["X-WAF-Action"] = "blocked_cc"
                ngx.exit(429)
            end
        elseif config.cc_enabled then
            -- 传统CC防护（不使用自适应学习）
            if cc.check(site_id, client_ip, config.cc_limit) then
                log_attack(site_id, client_ip, "blocked_cc", uri)
                ngx.header["X-WAF-Action"] = "blocked_cc"
                ngx.exit(429)
            end
        end

        -- 3. 白名单检查（白名单IP跳过所有检测）
        if ip_manager.is_whitelisted(site_id, client_ip) then
            return
        end

        -- 4. SQL 注入检查
        if config.sqli_enabled then
            local args = ngx.req.get_uri_args()
            for key, value in pairs(args) do
                local check_val = type(value) == "table" and table.concat(value, ",") or value
                if rules.check_sqli(check_val) then
                    log_attack(site_id, client_ip, "sqli", uri)
                    if is_blocking_mode(config.mode) then
                        ngx.header["X-WAF-Action"] = "blocked_sqli"
                        ngx.exit(403)
                    end
                end
            end
        end

        -- 5. XSS 检查
        if config.xss_enabled then
            local args = ngx.req.get_uri_args()
            for key, value in pairs(args) do
                local check_val = type(value) == "table" and table.concat(value, ",") or value
                if rules.check_xss(check_val) then
                    log_attack(site_id, client_ip, "xss", uri)
                    if is_blocking_mode(config.mode) then
                        ngx.header["X-WAF-Action"] = "blocked_xss"
                        ngx.exit(403)
                    end
                end
            end
        end

        -- 6. 路径遍历检查
        if config.path_traversal_enabled and rules.check_path_traversal(uri) then
            log_attack(site_id, client_ip, "path_traversal", uri)
            if is_blocking_mode(config.mode) then
                ngx.header["X-WAF-Action"] = "blocked_path_traversal"
                ngx.exit(403)
            end
        end

        -- 6.1 命令注入检查
        if config.cmd_injection_enabled then
            local args = ngx.req.get_uri_args()
            for key, value in pairs(args) do
                local check_val = type(value) == "table" and table.concat(value, ",") or value
                if rules.check_command_injection(check_val) then
                    log_attack(site_id, client_ip, "cmd_injection", uri)
                    if is_blocking_mode(config.mode) then
                        ngx.header["X-WAF-Action"] = "blocked_cmd_injection"
                        ngx.exit(403)
                    end
                end
            end
        end

        -- 6.2 文件包含检查
        if config.file_inclusion_enabled then
            local args = ngx.req.get_uri_args()
            for key, value in pairs(args) do
                local check_val = type(value) == "table" and table.concat(value, ",") or value
                if rules.check_file_inclusion(check_val) then
                    log_attack(site_id, client_ip, "file_inclusion", uri)
                    if is_blocking_mode(config.mode) then
                        ngx.header["X-WAF-Action"] = "blocked_file_inclusion"
                        ngx.exit(403)
                    end
                end
            end
        end

        -- 7. User-Agent 检查
        if config.ua_check_enabled then
            local ua = ngx.req.get_headers()["user-agent"]
            if rules.check_bad_ua(ua) then
                log_attack(site_id, client_ip, "bad_ua", uri)
                if is_blocking_mode(config.mode) then
                    ngx.header["X-WAF-Action"] = "blocked_bad_ua"
                    ngx.exit(403)
                end
            end
        end

        -- 7. POST Body 检查 (仅在小包时开启以保护性能)
        if ngx.var.request_method == "POST" then
            local content_length = tonumber(ngx.var.content_length) or 0
            if content_length > 0 and content_length < 1024 * 1024 then -- 1MB 限制
                ngx.req.read_body()
                local body_data = ngx.req.get_body_data()
                if body_data then
                    if rules.check_sqli(body_data) or rules.check_xss(body_data) or rules.check_command_injection(body_data) or rules.check_file_inclusion(body_data) then
                        log_attack(site_id, client_ip, "body_attack", uri)
                        if is_blocking_mode(config.mode) then
                            ngx.header["X-WAF-Action"] = "blocked_body"
                            ngx.exit(403)
                        end
                    end
                end
            end
        end

        -- 8. 更新IP行为画像（自适应学习）
        if config.ip_profile_enabled and config.adaptive_learning_enabled then
            adaptive.update_ip_profile(client_ip, uri, ngx.status, ngx.req.get_method())

            -- 检查IP是否可疑（可选：对高度可疑IP进行额外限制）
            if adaptive.is_suspicious_ip(client_ip, 70) then
                ngx.log(ngx.WARN, "[WAF] Suspicious IP detected: ", client_ip)
                -- 可以在这里添加额外的限制逻辑
                -- 例如：adaptive.log_security_event("suspicious_ip", client_ip, {...})
            end
        end
    end)

    if not ok then
        ngx.log(ngx.ERR, "[WAF] Internal error: ", tostring(err))
        -- 失败时应该放行，避免影响业务
    end
end

-- 兼容入口：面板生成的 vhost 配置统一调用 waf.execute()
_M.execute = _M.run

-- 清除进程内配置缓存（配置更新时调用）
function _M.invalidate_cache()
    config_cache = {}
end

return _M
