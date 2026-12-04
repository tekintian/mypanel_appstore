# WAF 模块配置指南

## 📋 概述

OpenResty WAF 支持细粒度的模块控制，您可以在站点管理面板中为每个站点独立启用/禁用各个安全模块。

---

## 🔧 配置结构

WAF 配置存储在 `ngx.shared.waf_cache` 中，键名为 `config:{site_id}`。

### 完整配置示例

```json
{
  "enabled": true,                    // WAF总开关
  "mode": "blocking",                 // 模式: blocking(拦截) / detection(仅检测)
  "cc_limit": 100,                    // CC防护阈值（requests/minute）

  // 模块开关
  "cc_enabled": true,                 // CC防护
  "sqli_enabled": true,               // SQL注入检测
  "xss_enabled": true,                // XSS攻击检测
  "path_traversal_enabled": true,     // 路径遍历检测
  "cmd_injection_enabled": true,      // 命令注入检测
  "file_inclusion_enabled": true,     // 文件包含检测
  "ua_check_enabled": true,           // User-Agent检查
  "adaptive_learning_enabled": true,  // 自适应学习
  "ip_profile_enabled": true          // IP行为画像
}
```

---

## 🎛️ 模块说明

### 1. CC防护 (`cc_enabled`)
- **功能**: 防止CC攻击（Challenge Collapsar）
- **默认**: 启用
- **配合**: 当 `adaptive_learning_enabled=true` 时，使用动态阈值；否则使用固定阈值 `cc_limit`

### 2. SQL注入检测 (`sqli_enabled`)
- **功能**: 检测SQL注入攻击
- **检测范围**: GET参数、POST Body
- **默认**: 启用

### 3. XSS攻击检测 (`xss_enabled`)
- **功能**: 检测跨站脚本攻击
- **检测范围**: GET参数、POST Body
- **默认**: 启用

### 4. 路径遍历检测 (`path_traversal_enabled`)
- **功能**: 防止目录遍历攻击（如 `../../etc/passwd`）
- **默认**: 启用

### 5. 命令注入检测 (`cmd_injection_enabled`)
- **功能**: 检测系统命令注入
- **默认**: 启用
- **注意**: 当前版本在rules.lua中实现，后续可添加独立开关

### 6. 文件包含检测 (`file_inclusion_enabled`)
- **功能**: 检测本地/远程文件包含攻击
- **默认**: 启用
- **注意**: 当前版本在rules.lua中实现，后续可添加独立开关

### 7. User-Agent检查 (`ua_check_enabled`)
- **功能**: 拦截恶意爬虫和扫描器
- **检测**: sqlmap、nikto、nmap等工具特征
- **默认**: 启用

### 8. 自适应学习 (`adaptive_learning_enabled`)
- **功能**:
  - 动态调整CC防护阈值
  - 记录安全事件用于分析
  - 智能识别异常流量模式
- **依赖**: 需要 `waf.adaptive_learning` 模块
- **默认**: 启用

### 9. IP行为画像 (`ip_profile_enabled`)
- **功能**:
  - 追踪每个IP的访问模式
  - 计算可疑度评分
  - 识别潜在威胁IP
- **依赖**: 需要 `adaptive_learning_enabled=true`
- **默认**: 启用

---

## 💻 Go后端配置API示例

### 设置站点WAF配置

```go
// POST /api/v2/core/waf/config/:site_id
func SetWAFConfig(c *gin.Context) {
    siteID := c.Param("site_id")

    var config WAFConfig
    if err := c.ShouldBindJSON(&config); err != nil {
        c.JSON(400, gin.H{"error": err.Error()})
        return
    }

    // 存储到Redis或SQLite
    configJSON, _ := json.Marshal(config)
    redis.Set("waf:config:"+siteID, configJSON, 0)

    // 同步到OpenResty共享内存
    // 通过API调用OpenResty的管理接口
    syncToOpenResty(siteID, config)

    c.JSON(200, gin.H{"message": "配置已更新"})
}
```

### 配置数据结构

```go
type WAFConfig struct {
    Enabled              bool   `json:"enabled"`
    Mode                 string `json:"mode"`                 // "blocking" or "detection"
    CCLimit              int    `json:"cc_limit"`

    // 模块开关
    CCEnabled            bool   `json:"cc_enabled"`
    SQLiEnabled          bool   `json:"sqli_enabled"`
    XSSEnabled           bool   `json:"xss_enabled"`
    PathTraversalEnabled bool   `json:"path_traversal_enabled"`
    CmdInjectionEnabled  bool   `json:"cmd_injection_enabled"`
    FileInclusionEnabled bool   `json:"file_inclusion_enabled"`
    UACheckEnabled       bool   `json:"ua_check_enabled"`
    AdaptiveLearningEnabled bool `json:"adaptive_learning_enabled"`
    IPProfileEnabled     bool   `json:"ip_profile_enabled"`
}
```

---

## 🌐 前端界面设计建议

### 站点WAF设置页面

```vue
<template>
  <el-form label-width="120px">
    <!-- 总开关 -->
    <el-form-item label="WAF状态">
      <el-switch v-model="config.enabled" />
    </el-form-item>

    <!-- 工作模式 -->
    <el-form-item label="工作模式" v-if="config.enabled">
      <el-radio-group v-model="config.mode">
        <el-radio label="blocking">拦截模式</el-radio>
        <el-radio label="detection">检测模式</el-radio>
      </el-radio-group>
    </el-form-item>

    <!-- CC防护 -->
    <el-divider content-position="left">CC防护</el-divider>
    <el-form-item label="启用CC防护" v-if="config.enabled">
      <el-switch v-model="config.cc_enabled" />
    </el-form-item>
    <el-form-item label="CC阈值" v-if="config.enabled && config.cc_enabled && !config.adaptive_learning_enabled">
      <el-input-number v-model="config.cc_limit" :min="10" :max="1000" />
      <span class="tip">每分钟请求数</span>
    </el-form-item>

    <!-- 攻击检测 -->
    <el-divider content-position="left">攻击检测</el-divider>
    <el-form-item label="SQL注入检测" v-if="config.enabled">
      <el-switch v-model="config.sqli_enabled" />
    </el-form-item>
    <el-form-item label="XSS攻击检测" v-if="config.enabled">
      <el-switch v-model="config.xss_enabled" />
    </el-form-item>
    <el-form-item label="路径遍历检测" v-if="config.enabled">
      <el-switch v-model="config.path_traversal_enabled" />
    </el-form-item>
    <el-form-item label="User-Agent检查" v-if="config.enabled">
      <el-switch v-model="config.ua_check_enabled" />
    </el-form-item>

    <!-- 智能防护 -->
    <el-divider content-position="left">智能防护</el-divider>
    <el-form-item label="自适应学习" v-if="config.enabled">
      <el-switch v-model="config.adaptive_learning_enabled" />
      <span class="tip">自动调整防护策略</span>
    </el-form-item>
    <el-form-item label="IP行为画像" v-if="config.enabled && config.adaptive_learning_enabled">
      <el-switch v-model="config.ip_profile_enabled" />
      <span class="tip">追踪IP访问模式</span>
    </el-form-item>

    <el-form-item>
      <el-button type="primary" @click="saveConfig">保存配置</el-button>
    </el-form-item>
  </el-form>
</template>
```

---

## 🔄 配置同步流程

```
┌─────────────┐
│ 用户修改配置 │
└──────┬──────┘
       │
       ▼
┌─────────────┐
│ Go后端API   │ ← 接收配置并验证
└──────┬──────┘
       │
       ▼
┌─────────────┐
│ 数据库存储   │ ← PostgreSQL/SQLite
└──────┬──────┘
       │
       ▼
┌─────────────┐
│ Redis缓存    │ ← 快速读取
└──────┬──────┘
       │
       ▼
┌──────────────────┐
│ OpenResty API    │ ← 调用管理接口
│ (127.0.0.1:8081) │
└──────┬───────────┘
       │
       ▼
┌──────────────────┐
│ waf_cache        │ ← 更新共享内存
│ config:{site_id} │
└──────┬───────────┘
       │
       ▼
┌─────────────┐
│ 立即生效     │ ← 无需重启Nginx
└─────────────┘
```

---

## 📊 性能优化建议

### 推荐的配置组合

#### 1. 高性能模式（低延迟优先）
```json
{
  "enabled": true,
  "mode": "detection",
  "cc_enabled": true,
  "sqli_enabled": false,
  "xss_enabled": false,
  "path_traversal_enabled": true,
  "ua_check_enabled": true,
  "adaptive_learning_enabled": false,
  "ip_profile_enabled": false
}
```

#### 2. 标准防护模式（平衡）
```json
{
  "enabled": true,
  "mode": "blocking",
  "cc_enabled": true,
  "sqli_enabled": true,
  "xss_enabled": true,
  "path_traversal_enabled": true,
  "ua_check_enabled": true,
  "adaptive_learning_enabled": true,
  "ip_profile_enabled": true
}
```

#### 3. 严格防护模式（安全优先）
```json
{
  "enabled": true,
  "mode": "blocking",
  "cc_enabled": true,
  "sqli_enabled": true,
  "xss_enabled": true,
  "path_traversal_enabled": true,
  "cmd_injection_enabled": true,
  "file_inclusion_enabled": true,
  "ua_check_enabled": true,
  "adaptive_learning_enabled": true,
  "ip_profile_enabled": true
}
```

---

## ⚠️ 注意事项

1. **配置缓存**: 配置更新后会自动清除缓存，下次请求时重新加载
2. **性能影响**: 启用越多模块，性能开销越大
3. **自适应学习**: 需要运行一段时间才能建立准确的基线
4. **误报处理**: 建议先使用 `detection` 模式观察，确认无误报后再切换到 `blocking` 模式
5. **白名单**: 对于可信IP，建议使用IP白名单功能跳过所有检测

---

## 🔍 调试技巧

### 查看当前配置

```bash
# 进入OpenResty容器
docker exec -it openresty sh

# 使用lua命令行查看配置
/usr/local/openresty/luajit/bin/luajit -e "
local shared = ngx.shared.waf_cache
local config = shared:get('config:example_com')
if config then
    print('Config:', config)
else
    print('No config found')
end
"
```

### 测试模块开关

```bash
# 临时禁用某个模块进行测试
curl -X POST http://127.0.0.1:8081/api/waf/config/example_com \
  -H "Content-Type: application/json" \
  -d '{"sqli_enabled": false}'
```

---

## 📝 更新日志

- **v1.0** (2026-04-17): 初始版本，支持9个模块的独立开关控制
