# WAF 模块开关 - 快速参考

## 🚀 快速开始

### 1. 执行数据库迁移
```bash
mysql -u root -p mypanel < core/migrations/add_waf_module_switches.sql
```

### 2. 编译Go后端
```bash
cd core && go build -o mypanel-core ./cmd/server
```

### 3. 重启服务
```bash
systemctl restart mypanel-core
```

---

## 📋 9个模块开关

| 字段名 | JSON键 | 默认值 | 功能 |
|--------|--------|--------|------|
| `CCEnabled` | `ccEnabled` | ✅ true | CC防护 |
| `SQLiEnabled` | `sqliEnabled` | ✅ true | SQL注入检测 |
| `XSSEnabled` | `xssEnabled` | ✅ true | XSS检测 |
| `PathTraversalEnabled` | `pathTraversalEnabled` | ✅ true | 路径遍历检测 |
| `CmdInjectionEnabled` | `cmdInjectionEnabled` | ✅ true | 命令注入检测 |
| `FileInclusionEnabled` | `fileInclusionEnabled` | ✅ true | 文件包含检测 |
| `UACheckEnabled` | `uaCheckEnabled` | ✅ true | User-Agent检查 |
| `AdaptiveLearning` | `adaptiveLearning` | ✅ true | 自适应学习 |
| `IPProfileEnabled` | `ipProfileEnabled` | ✅ true | IP行为画像 |

---

## 💻 API示例

### 创建配置
```bash
POST /core/xpack/waf/config
{
  "websiteId": 1,
  "website": "example.com",
  "enabled": true,
  "mode": "defense",
  "sqliEnabled": true,
  "xssEnabled": true,
  "cmdInjectionEnabled": false  // 禁用某个模块
}
```

### 更新配置
```bash
PUT /core/xpack/waf/config/1
{
  "sqliEnabled": false  // 只更新这个字段
}
```

### 查询配置
```bash
GET /core/xpack/waf/config/1
```

---

## 🎯 三种预设配置

### 高性能模式
```json
{
  "ccEnabled": true,
  "sqliEnabled": false,
  "xssEnabled": false,
  "pathTraversalEnabled": false,
  "cmdInjectionEnabled": false,
  "fileInclusionEnabled": false,
  "uaCheckEnabled": true,
  "adaptiveLearning": false,
  "ipProfileEnabled": false
}
```
**性能**: ~98% | **适用**: 高流量API

### 标准防护模式
```json
{
  "ccEnabled": true,
  "sqliEnabled": true,
  "xssEnabled": true,
  "pathTraversalEnabled": true,
  "cmdInjectionEnabled": false,
  "fileInclusionEnabled": false,
  "uaCheckEnabled": true,
  "adaptiveLearning": true,
  "ipProfileEnabled": true
}
```
**性能**: ~92% | **适用**: 普通网站

### 最高安全模式
```json
{
  "ccEnabled": true,
  "sqliEnabled": true,
  "xssEnabled": true,
  "pathTraversalEnabled": true,
  "cmdInjectionEnabled": true,
  "fileInclusionEnabled": true,
  "uaCheckEnabled": true,
  "adaptiveLearning": true,
  "ipProfileEnabled": true
}
```
**性能**: ~85% | **适用**: 金融/政务

---

## 🔧 调试命令

### 查看OpenResty配置
```bash
docker exec openresty lua-resty-cli -e '
local cache = ngx.shared.waf_cache
local config = cache:get("config:example_com")
if config then
  local cjson = require "cjson"
  print(cjson.encode(cjson.decode(config)))
end
'
```

### 清除缓存
```bash
curl http://localhost:8081/waf/config/clear?site_id=example_com
```

### 查看WAF日志
```bash
docker logs openresty 2>&1 | grep "\[WAF\]"
```

---

## ⚠️ 注意事项

1. **依赖关系**: `ipProfileEnabled` 依赖 `adaptiveLearning`
2. **指针类型**: Update时使用 `*bool`，只有显式提供的字段才会更新
3. **默认值**: 所有模块默认为 `true`（最安全）
4. **实时同步**: 配置更新后立即同步到OpenResty
5. **性能影响**: 开启的模块越多，性能开销越大

---

## 📁 相关文件

- **模型**: `core/app/model/waf.go`
- **DTO**: `core/app/dto/waf.go`
- **服务**: `core/app/service/waf.go`, `waf_sync.go`
- **前端接口**: `frontend/src/xpack/interface/waf.ts`
- **前端组件**: `frontend/src/views/website/waf/WAFModuleConfig.vue`
- **Lua核心**: `appstore/apps/openresty/*/build/waf/core.lua`
- **迁移脚本**: `core/migrations/add_waf_module_switches.sql`
- **详细文档**: `appstore/apps/openresty/*/build/waf/WAF_MODULE_SWITCHES_GUIDE.md`

---

**版本**: v1.0 | **日期**: 2026-04-17
