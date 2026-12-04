-- WAF Cache Adapter Module
-- Provides unified cache interface with pluggable backends
-- Supports: shared_dict, file, redis, smart (hybrid)

local _M = {}
local _VERSION = "2.0.0"

-- Load configuration
local function load_config()
    -- Try to get config path from environment variable first
    local config_file = os.getenv("WAF_CACHE_CONFIG_PATH")
    if not config_file or config_file == "" then
        -- Fallback to default paths
        local base_dir = os.getenv("MYPANEL_RUNTIME_DIR") or os.getenv("BASE_DIR")
        if base_dir and base_dir ~= "" then
            config_file = base_dir .. "/mypanel/runtime/waf/cache_config.lua"
        else
            config_file = "/etc/waf/cache_config.lua"
        end
    end

    local f = io.open(config_file, "r")
    if not f then
        -- Return default config
        return {
            cache_type = "shared_dict",
            cache_ttl = 3600,
            enable_monitoring = true,
            shared_dict_size = "5m"
        }
    end

    local content = f:read("*all")
    f:close()

    local config = {}
    local func, err = loadstring(content)
    if func then
        config = func()
    end

    return config
end

-- Shared Dict Backend
local SharedDictBackend = {}
SharedDictBackend.__index = SharedDictBackend

function SharedDictBackend:new(dict_name)
    local instance = setmetatable({}, SharedDictBackend)
    instance.dict = ngx.shared[dict_name or "waf_cache"]
    instance.stats = {
        hits = 0,
        misses = 0,
        errors = 0
    }
    return instance
end

function SharedDictBackend:get(key)
    local value, flags = self.dict:get(key)
    if value then
        self.stats.hits = self.stats.hits + 1
        return value
    else
        self.stats.misses = self.stats.misses + 1
        return nil
    end
end

function SharedDictBackend:set(key, value, ttl)
    local success, err = self.dict:set(key, value, ttl or 3600)
    if not success then
        self.stats.errors = self.stats.errors + 1
        return false, err
    end
    return true
end

function SharedDictBackend:delete(key)
    local success, err = self.dict:delete(key)
    if not success then
        self.stats.errors = self.stats.errors + 1
        return false, err
    end
    return true
end

function SharedDictBackend:get_stats()
    return self.stats
end

-- File Backend
local FileBackend = {}
FileBackend.__index = FileBackend

function FileBackend:new(cache_dir)
    local instance = setmetatable({}, FileBackend)

    -- Use provided cache_dir, or try environment variable, or fallback to default
    if not cache_dir or cache_dir == "" then
        local base_dir = os.getenv("MYPANEL_RUNTIME_DIR") or os.getenv("BASE_DIR")
        if base_dir and base_dir ~= "" then
            cache_dir = base_dir .. "/mypanel/runtime/waf/cache"
        else
            cache_dir = "/etc/waf/cache"
        end
    end

    instance.cache_dir = cache_dir
    instance.stats = {
        hits = 0,
        misses = 0,
        errors = 0
    }

    -- Ensure cache directory exists
    os.execute("mkdir -p " .. instance.cache_dir)

    return instance
end

function FileBackend:_get_filepath(key)
    -- Hash the key to create a safe filename
    local hash = ngx.md5(key)
    return self.cache_dir .. "/" .. hash .. ".cache"
end

function FileBackend:get(key)
    local filepath = self:_get_filepath(key)
    local f = io.open(filepath, "r")
    if not f then
        self.stats.misses = self.stats.misses + 1
        return nil
    end

    local content = f:read("*all")
    f:close()

    if content and content ~= "" then
        self.stats.hits = self.stats.hits + 1
        return content
    else
        self.stats.misses = self.stats.misses + 1
        return nil
    end
end

function FileBackend:set(key, value, ttl)
    local filepath = self:_get_filepath(key)
    local f = io.open(filepath, "w")
    if not f then
        self.stats.errors = self.stats.errors + 1
        return false, "Failed to open file for writing"
    end

    -- Store with timestamp for TTL checking
    local data = {
        timestamp = ngx.time(),
        ttl = ttl or 3600,
        value = value
    }

    local cjson = require "cjson"
    local json_data = cjson.encode(data)

    f:write(json_data)
    f:close()

    return true
end

function FileBackend:delete(key)
    local filepath = self:_get_filepath(key)
    local success = os.remove(filepath)
    if not success then
        self.stats.errors = self.stats.errors + 1
        return false, "Failed to delete file"
    end
    return true
end

function FileBackend:get_stats()
    return self.stats
end

-- Redis Backend (requires lua-resty-redis)
local RedisBackend = {}
RedisBackend.__index = RedisBackend

function RedisBackend:new(config)
    local instance = setmetatable({}, RedisBackend)
    instance.host = config.redis_host or "127.0.0.1"
    instance.port = config.redis_port or 6379
    instance.db = config.redis_db or 0
    instance.password = config.redis_password or ""
    instance.timeout = config.redis_timeout or 1000
    instance.pool_size = config.redis_pool_size or 100
    instance.key_prefix = config.key_prefix or "waf:"
    instance.stats = {
        hits = 0,
        misses = 0,
        errors = 0
    }
    return instance
end

function RedisBackend:_get_redis()
    local redis = require "resty.redis"
    local red = redis:new()

    red:set_timeout(self.timeout)

    local ok, err = red:connect(self.host, self.port)
    if not ok then
        self.stats.errors = self.stats.errors + 1
        return nil, "Failed to connect to Redis: " .. err
    end

    if self.password and self.password ~= "" then
        local ok, err = red:auth(self.password)
        if not ok then
            self.stats.errors = self.stats.errors + 1
            return nil, "Failed to authenticate: " .. err
        end
    end

    if self.db > 0 then
        local ok, err = red:select(self.db)
        if not ok then
            self.stats.errors = self.stats.errors + 1
            return nil, "Failed to select DB: " .. err
        end
    end

    return red
end

function RedisBackend:_return_to_pool(red)
    local ok, err = red:set_keepalive(10000, self.pool_size)
    if not ok then
        ngx.log(ngx.WARN, "Failed to set keepalive: ", err)
    end
end

function RedisBackend:get(key)
    local red, err = self:_get_redis()
    if not red then
        return nil, err
    end

    local value, err = red:get(self.key_prefix .. key)
    self:_return_to_pool(red)

    if not value or value == ngx.null then
        self.stats.misses = self.stats.misses + 1
        return nil
    end

    if err then
        self.stats.errors = self.stats.errors + 1
        return nil, err
    end

    self.stats.hits = self.stats.hits + 1
    return value
end

function RedisBackend:set(key, value, ttl)
    local red, err = self:_get_redis()
    if not red then
        return false, err
    end

    local ok, err = red:setex(self.key_prefix .. key, ttl or 3600, value)
    self:_return_to_pool(red)

    if not ok then
        self.stats.errors = self.stats.errors + 1
        return false, err
    end

    return true
end

function RedisBackend:delete(key)
    local red, err = self:_get_redis()
    if not red then
        return false, err
    end

    local ok, err = red:del(self.key_prefix .. key)
    self:_return_to_pool(red)

    if not ok then
        self.stats.errors = self.stats.errors + 1
        return false, err
    end

    return true
end

function RedisBackend:get_stats()
    return self.stats
end

-- Smart Hybrid Backend (L1 + L2)
local SmartHybridBackend = {}
SmartHybridBackend.__index = SmartHybridBackend

function SmartHybridBackend:new(config)
    local instance = setmetatable({}, SmartHybridBackend)

    -- L1: shared_dict (high-frequency data, microsecond speed)
    instance.l1 = ngx.shared.waf_cache

    -- L2: File or Redis (persistence layer)
    local l2_type = config.smart_l2_backend or "file"
    if l2_type == "redis" then
        instance.l2 = RedisBackend:new(config)
    else
        instance.l2 = FileBackend:new(config.file_cache_dir)
    end

    instance.config = config
    instance.stats = {
        l1_hits = 0,
        l2_hits = 0,
        misses = 0,
        errors = 0
    }

    return instance
end

function SmartHybridBackend:get(key)
    -- L1 query (fast path)
    local value = self.l1:get(key)
    if value then
        self.stats.l1_hits = self.stats.l1_hits + 1
        return value
    end

    -- L2 query (persistence layer)
    value = self.l2:get(key)
    if value then
        self.stats.l2_hits = self.stats.l2_hits + 1

        -- Backfill to L1 for future requests
        local ttl = self.config.cache_ttl or 3600
        self.l1:set(key, value, ttl)

        return value
    end

    self.stats.misses = self.stats.misses + 1
    return nil
end

function SmartHybridBackend:set(key, value, ttl)
    -- Write to both L1 and L2
    local ttl_val = ttl or (self.config.cache_ttl or 3600)

    -- L1 write
    local ok1, err1 = self.l1:set(key, value, ttl_val)
    if not ok1 then
        self.stats.errors = self.stats.errors + 1
        ngx.log(ngx.WARN, "[WAF] Smart cache L1 write failed: ", err1)
    end

    -- L2 write
    local ok2, err2 = self.l2:set(key, value, ttl_val)
    if not ok2 then
        self.stats.errors = self.stats.errors + 1
        ngx.log(ngx.WARN, "[WAF] Smart cache L2 write failed: ", err2)
        return false, err2
    end

    return true
end

function SmartHybridBackend:delete(key)
    -- Delete from both L1 and L2
    self.l1:delete(key)
    return self.l2:delete(key)
end

function SmartHybridBackend:get_stats()
    local total_hits = self.stats.l1_hits + self.stats.l2_hits
    local total = total_hits + self.stats.misses
    return {
        l1_hits = self.stats.l1_hits,
        l2_hits = self.stats.l2_hits,
        total_hits = total_hits,
        misses = self.stats.misses,
        errors = self.stats.errors,
        hit_rate = total_hits > 0
            and string.format("%.2f%%", total_hits / total * 100)
            or "0%"
    }
end

-- Cache Adapter Factory
function _M.create_cache(config)
    config = config or load_config()
    local cache_type = config.cache_type or "shared_dict"

    if cache_type == "smart" then
        -- Smart hybrid mode: L1 shared_dict + L2 File/Redis
        return SmartHybridBackend:new(config)
    elseif cache_type == "shared_dict" then
        return SharedDictBackend:new("waf_cache")
    elseif cache_type == "file" then
        return FileBackend:new(config.file_cache_dir)
    elseif cache_type == "redis" then
        return RedisBackend:new(config)
    else
        ngx.log(ngx.ERR, "Unknown cache type: ", cache_type, ", falling back to shared_dict")
        return SharedDictBackend:new("waf_cache")
    end
end

-- Get cache statistics
function _M.get_cache_stats(cache_backend)
    if cache_backend and cache_backend.get_stats then
        return cache_backend:get_stats()
    end
    return nil
end

_M._VERSION = _VERSION
return _M
