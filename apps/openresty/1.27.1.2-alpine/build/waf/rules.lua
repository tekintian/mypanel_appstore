local _M = {}

-- 预编译正则表达式以提升性能 (LuaJIT PCRE JIT)
-- 使用惰性初始化，避免在模块加载时访问 ngx

-- 说明：本镜像未内置 lua-resty-core，ngx.re.compile 不可用，
-- 因此规则统一保存为字符串，由 ngx.re.match 配合 "j" 选项复用 nginx 正则缓存
local sqli_patterns, xss_patterns, path_traversal_patterns
local command_injection_patterns, file_inclusion_patterns, bad_ua_patterns
local patterns_initialized = false

local function init_patterns()
    if patterns_initialized then return end

    -- SQL 注入检测规则
    sqli_patterns = {
        "(union\\s+select|select\\s+.*\\s+from)",
        "(or|and)\\s+['\"]?\\d+['\"]?\\s*=\\s*['\"]?\\d+",
        "(sleep|benchmark|waitfor|extractvalue|updatexml)\\s*\\(",
        "(load_file|into\\s+outfile|into\\s+dumpfile)\\s*\\(",
        "(information_schema|mysql\\.|pg_catalog\\.)",
        "(char\\(|chr\\(|concat\\()"
    }

    -- XSS 攻击检测规则
    xss_patterns = {
        "<script[^>]*>",
        "javascript:",
        "on(error|load|click|mouseover|focus|blur)\\s*=",
        "<(iframe|embed|object|svg|math)[^>]*>",
        "expression\\s*\\(",
        "vbscript:"
    }

    -- 路径遍历检测规则
    path_traversal_patterns = {
        "\\.\\./",
        "/etc/(passwd|shadow|hosts|nginx)",
        "/proc/self/",
        "%00", -- Null byte
        "\\\\windows\\\\"
    }

    -- 命令注入检测规则
    command_injection_patterns = {
        "[;|`]\\s*(cat|ls|wget|curl|bash|sh|python|perl|ruby)",
        "\\$\\(.*\\)",
        "`.*`",
        ";\\s*(id|whoami|uname)"
    }

    -- 文件包含检测规则
    file_inclusion_patterns = {
        "(include|require)(_once)?\\s*\\(",
        "php://filter|php://input|data://",
        "expect://",
        "file://"
    }

    -- User-Agent 黑名单
    bad_ua_patterns = {
        "(sqlmap|nikto|nmap|masscan|dirbuster)",
        "(havij|acunetix|nessus|openvas)",
        "^$", -- Empty UA
        "^python-requests/",
        "^curl/"
    }

    patterns_initialized = true
end

function _M.check_sqli(str)
    init_patterns()
    if not str then return false end
    for _, pattern in ipairs(sqli_patterns) do
        if ngx.re.match(str, pattern, "jio") then
            return true
        end
    end
    return false
end

function _M.check_xss(str)
    init_patterns()
    if not str then return false end
    for _, pattern in ipairs(xss_patterns) do
        if ngx.re.match(str, pattern, "jio") then
            return true
        end
    end
    return false
end

function _M.check_path_traversal(str)
    init_patterns()
    if not str then return false end
    for _, pattern in ipairs(path_traversal_patterns) do
        if ngx.re.match(str, pattern, "jio") then
            return true
        end
    end
    return false
end

function _M.check_command_injection(str)
    init_patterns()
    if not str then return false end
    for _, pattern in ipairs(command_injection_patterns) do
        if ngx.re.match(str, pattern, "jio") then
            return true
        end
    end
    return false
end

function _M.check_file_inclusion(str)
    init_patterns()
    if not str then return false end
    for _, pattern in ipairs(file_inclusion_patterns) do
        if ngx.re.match(str, pattern, "jio") then
            return true
        end
    end
    return false
end

function _M.check_bad_ua(ua)
    init_patterns()
    if not ua then return false end
    for _, pattern in ipairs(bad_ua_patterns) do
        if ngx.re.match(ua, pattern, "jio") then
            return true
        end
    end
    return false
end

return _M
