# WAF 模块开关控制 - 配置指南

## 概述

本系统支持在站点管理面板中灵活控制各个WAF安全模块的启用/禁用状态。管理员可以根据不同网站的需求，精细化配置安全防护策略。

---

## 支持的模块开关

### 1. **CC防护 (cc_enabled)**
- **功能**: 防止CC攻击（Challenge Collapsar），限制单个IP的请求频率
- **默认值**: `true`
- **适用场景**:
  - ✅ 所有公开访问的网站
  - ❌ API接口频繁调用的服务（建议调整阈值而非关闭）

### 2. **SQL注入检测 (sqli_enabled)**
- **功能**: 检测并阻止SQL注入攻击
- **默认值**: `true`
- **适用场景**:
  - ✅ 所有有数据库交互的网站
  - ⚠️ 某些特殊API可能需要临时关闭（不推荐）

### 3. **XSS检测 (xss_enabled)**
- **功能**: 检测并阻止跨站脚本攻击
- **默认值**: `true`
- **适用场景**:
  - ✅ 所有允许用户输入的网站
  - ❌ 纯静态网站（可关闭以提升性能）

### 4. **路径遍历检测 (path_traversal_enabled)**
- **功能**: 防止目录遍历攻击（如 `../../etc/passwd`）
- **默认值**: `true`
- **适用场景**:
  - ✅ 所有提供文件下载/上传功能的网站
  - ❌ 无文件系统操作的API服务

### 5. **命令注入检测 (cmd_injection_enabled)**
- **功能**: 防止操作系统命令注入攻击
- **默认值**: `true`
- **适用场景**:
  - ✅ 所有执行系统命令的网站
  - ❌ 纯前端展示页面

### 6. **文件包含检测 (file_inclusion_enabled)**
- **功能**: 防止本地/远程文件包含攻击
- **默认值**: `true`
- **适用场景**:
  - ✅ 使用动态文件包含的网站
  - ❌ 无文件包含功能的现代框架应用

### 7. **User-Agent检查 (ua_check_enabled)**
- **功能**: 拦截恶意爬虫和扫描器
- **默认值**: `true`
- **适用场景**:
  - ✅ 需要防范自动化攻击的网站
  - ❌ 需要允许特定爬虫访问的网站（建议添加白名单而非关闭）

### 8. **自适应学习 (adaptive_learning_enabled)**
- **功能**: 基于机器学习的动态威胁检测
- **依赖**: 需要 `adaptive_learning.lua` 模块
- **默认值**: `true`
- **适用场景**:
  - ✅ 高安全要求的网站
  - ❌ 低流量网站（学习数据不足时效果有限）

### 9. **IP行为画像 (ip_profile_enabled)**
- **功能**: 跟踪和分析IP的行为模式
- **依赖**: 需要开启 `adaptive_learning_enabled`
- **默认值**: `true`
- **适用场景**:
  - ✅ 需要长期监控的网站
  - ❌ 隐私要求极高的场景

---

## 配置方式

### 方式一：通过Go后端API

#### 创建WAF配置时设置模块开关

```go
POST /core/xpack/waf/config

{
    "websiteId": 1,
    "website": "example.com",
    "enabled": true,
    "mode": "defense",

    // 模块开关配置
    "ccEnabled": true,
    "sqliEnabled": true,
    "xssEnabled": true,
    "pathTraversalEnabled": true,
    "cmdInjectionEnabled": false,  // 禁用命令注入检测
    "fileInclusionEnabled": false, // 禁用文件包含检测
    "uaCheckEnabled": true,
    "adaptiveLearning": true,
    "ipProfileEnabled": true
}
```

#### 更新WAF配置时修改模块开关

```go
PUT /core/xpack/waf/config/{id}

{
    "enabled": true,
    "mode": "defense",

    // 只更新需要的模块（其他保持不变）
    "cmdInjectionEnabled": false,
    "fileInclusionEnabled": false
}
```

**注意**: 使用指针类型（`*bool`），只有显式提供的字段才会被更新。

#### 查询WAF配置

```go
GET /core/xpack/waf/config/{id}

Response:
{
    "id": 1,
    "websiteId": 1,
    "website": "example.com",
    "enabled": true,
    "mode": "defense",

    // 当前模块开关状态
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

---

### 方式二：通过前端界面（待实现）

#### 设计建议

在站点WAF设置页面添加"高级模块配置"区域：

```vue
<template>
  <el-card class="waf-module-config">
    <template #header>
      <div class="card-header">
        <span>WAF 模块配置</span>
        <el-switch v-model="config.enabled" active-text="启用WAF" />
      </div>
    </template>

    <el-form label-width="180px">
      <!-- 基础防护 -->
      <el-divider content-position="left">基础防护</el-divider>

      <el-form-item label="CC防护">
        <el-switch v-model="config.ccEnabled" />
        <span class="form-tip">限制单IP请求频率，防止CC攻击</span>
      </el-form-item>

      <el-form-item label="SQL注入检测">
        <el-switch v-model="config.sqliEnabled" />
        <span class="form-tip">检测并阻止SQL注入攻击</span>
      </el-form-item>

      <el-form-item label="XSS检测">
        <el-switch v-model="config.xssEnabled" />
        <span class="form-tip">检测并阻止跨站脚本攻击</span>
      </el-form-item>

      <!-- 高级防护 -->
      <el-divider content-position="left">高级防护</el-divider>

      <el-form-item label="路径遍历检测">
        <el-switch v-model="config.pathTraversalEnabled" />
        <span class="form-tip">防止目录遍历攻击</span>
      </el-form-item>

      <el-form-item label="命令注入检测">
        <el-switch v-model="config.cmdInjectionEnabled" />
        <span class="form-tip">防止操作系统命令注入</span>
      </el-form-item>

      <el-form-item label="文件包含检测">
        <el-switch v-model="config.fileInclusionEnabled" />
        <span class="form-tip">防止本地/远程文件包含攻击</span>
      </el-form-item>

      <el-form-item label="User-Agent检查">
        <el-switch v-model="config.uaCheckEnabled" />
        <span class="form-tip">拦截恶意爬虫和扫描器</span>
      </el-form-item>

      <!-- AI增强防护 -->
      <el-divider content-position="left">AI增强防护</el-divider>

      <el-form-item label="自适应学习">
        <el-switch v-model="config.adaptiveLearning" />
        <span class="form-tip">基于机器学习的动态威胁检测</span>
      </el-form-item>

      <el-form-item label="IP行为画像">
        <el-switch
          v-model="config.ipProfileEnabled"
          :disabled="!config.adaptiveLearning"
        />
        <span class="form-tip">跟踪和分析IP行为模式（需开启自适应学习）</span>
      </el-form-item>

      <!-- 操作按钮 -->
      <el-form-item>
        <el-button type="primary" @click="saveConfig">保存配置</el-button>
        <el-button @click="resetConfig">恢复默认</el-button>
        <el-button @click="testConfig">测试配置</el-button>
      </el-form-item>
    </el-form>
  </el-card>
</template>

<script setup lang="ts">
import { ref, onMounted } from 'vue';
import { ElMessage } from 'element-plus';
import { getWAFConfigByWebsite, updateWAFConfig } from '@/xpack/api/modules/waf';

const props = defineProps<{
  websiteId: number;
  website: string;
}>();

const config = ref({
  enabled: true,
  mode: 'defense',
  ccEnabled: true,
  sqliEnabled: true,
  xssEnabled: true,
  pathTraversalEnabled: true,
  cmdInjectionEnabled: true,
  fileInclusionEnabled: true,
  uaCheckEnabled: true,
  adaptiveLearning: true,
  ipProfileEnabled: true,
});

// 加载配置
const loadConfig = async () => {
  try {
    const res = await getWAFConfigByWebsite(props.website);
    if (res && res.data) {
      Object.assign(config.value, res.data);
    }
  } catch (error) {
    ElMessage.error('加载配置失败');
  }
};

// 保存配置
const saveConfig = async () => {
  try {
    await updateWAFConfig(props.websiteId, {
      enabled: config.value.enabled,
      mode: config.value.mode,
      ccEnabled: config.value.ccEnabled,
      sqliEnabled: config.value.sqliEnabled,
      xssEnabled: config.value.xssEnabled,
      pathTraversalEnabled: config.value.pathTraversalEnabled,
      cmdInjectionEnabled: config.value.cmdInjectionEnabled,
      fileInclusionEnabled: config.value.fileInclusionEnabled,
      uaCheckEnabled: config.value.uaCheckEnabled,
      adaptiveLearning: config.value.adaptiveLearning,
      ipProfileEnabled: config.value.ipProfileEnabled,
    });
    ElMessage.success('配置已保存并同步到OpenResty');
  } catch (error) {
    ElMessage.error('保存配置失败');
  }
};

// 恢复默认
const resetConfig = () => {
  config.value = {
    enabled: true,
    mode: 'defense',
    ccEnabled: true,
    sqliEnabled: true,
    xssEnabled: true,
    pathTraversalEnabled: true,
    cmdInjectionEnabled: true,
    fileInclusionEnabled: true,
    uaCheckEnabled: true,
    adaptiveLearning: true,
    ipProfileEnabled: true,
  };
  ElMessage.info('已恢复默认配置（未保存）');
};

// 测试配置
const testConfig = () => {
  ElMessage.info('配置测试功能开发中...');
  // TODO: 发送测试请求验证各模块是否正常工作
};

onMounted(() => {
  loadConfig();
});
</script>

<style scoped>
.waf-module-config {
  margin-top: 20px;
}

.card-header {
  display: flex;
  justify-content: space-between;
  align-items: center;
}

.form-tip {
  margin-left: 10px;
  color: #909399;
  font-size: 12px;
}
</style>
```

---

## 配置同步流程

```mermaid
graph LR
    A[前端UI] -->|HTTP API| B[Go后端]
    B -->|更新数据库| C[(MySQL)]
    B -->|同步配置| D[OpenResty API]
    D -->|写入共享内存| E[lua_shared_dict waf_cache]
    E -->|Lua读取| F[WAF核心模块]
    F -->|根据开关执行检测| G[请求处理]
```

### 同步步骤

1. **用户在前端修改配置**
   - 点击保存按钮
   - 发送HTTP请求到Go后端

2. **Go后端处理**
   - 验证参数
   - 更新数据库中的 `waf_configs` 表
   - 调用 `WAFSyncService.SyncSiteConfig()`

3. **同步到OpenResty**
   - Go后端发送HTTP POST到 `http://openresty:8081/waf/config/sync`
   - 请求体包含完整的配置JSON

4. **OpenResty接收配置**
   - Lua `config_sync.sync_config()` 处理请求
   - 将配置写入 `ngx.shared.waf_cache`
   - 格式：`config:{site_id}` -> JSON字符串

5. **WAF模块读取配置**
   - 每次请求时，`core.lua` 调用 `get_site_config(site_id)`
   - 从共享内存读取配置
   - 根据开关决定是否执行对应检测

6. **缓存机制**
   - Lua层有内存缓存（`config_cache` 表）
   - 配置更新时需调用 `_M.invalidate_cache()` 清除缓存

---

## 性能优化建议

### 推荐配置组合

#### 1. **高性能模式**（适用于高流量API服务）
```json
{
  "enabled": true,
  "mode": "detection",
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
**优势**: 仅保留最基础的CC防护和UA检查，性能开销最小

#### 2. **标准防护模式**（适用于普通网站）
```json
{
  "enabled": true,
  "mode": "blocking",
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
**优势**: 平衡安全性和性能，覆盖常见攻击类型

#### 3. **最高安全模式**（适用于金融、政务等高安全要求网站）
```json
{
  "enabled": true,
  "mode": "blocking",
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
**优势**: 全模块开启，提供最全面的防护

---

## 调试技巧

### 1. 查看当前配置

```bash
# 进入OpenResty容器
docker exec -it openresty sh

# 查看共享内存中的配置
lua-resty-cli -e '
local cache = ngx.shared.waf_cache
local config = cache:get("config:example_com")
print(config)
'
```

### 2. 测试模块开关是否生效

```bash
# 测试SQL注入检测（假设已关闭sqliEnabled）
curl -H "Host: example.com" "http://localhost/test?id=1' OR '1'='1"

# 观察响应头
# 如果模块关闭，应该不会被拦截
# 如果模块开启，会返回 403 且 X-WAF-Action: blocked_sqli
```

### 3. 查看WAF日志

```bash
# 查看OpenResty错误日志
docker logs openresty 2>&1 | grep "\[WAF\]"

# 示例输出
# [WAF] {"ts":1713340800,"site":"example_com","ip":"192.168.1.100","type":"blocked_sqli","uri":"/test?id=1' OR '1'='1"}
```

### 4. 强制刷新配置缓存

```bash
# 方法1: 通过API清除缓存
curl http://localhost:8081/waf/config/clear?site_id=example_com

# 方法2: 重新同步配置
curl -X POST http://localhost:8081/waf/config/sync \
  -H "Content-Type: application/json" \
  -d '{"site_id":"example_com","config":{...}}'

# 方法3: 重启OpenResty（最后手段）
docker restart openresty
```

---

## 常见问题

### Q1: 修改配置后为什么不立即生效？

**A**: Lua层有内存缓存，需要清除缓存或等待下次请求时自动失效。

**解决方案**:
```bash
# 调用缓存清除API
curl http://localhost:8081/waf/config/clear?site_id=example_com
```

### Q2: 如何为不同网站设置不同的防护策略？

**A**: 每个网站的配置是独立的，可以分别设置。

**示例**:
```go
// 网站A：高安全要求
updateWAFConfig(websiteA.ID, {
  sqliEnabled: true,
  xssEnabled: true,
  adaptiveLearning: true,
})

// 网站B：高性能要求
updateWAFConfig(websiteB.ID, {
  sqliEnabled: false,
  xssEnabled: false,
  adaptiveLearning: false,
})
```

### Q3: 关闭某个模块会影响其他模块吗？

**A**: 不会。各模块独立运行，互不影响。

**例外**: `ipProfileEnabled` 依赖 `adaptiveLearning`，如果后者关闭，前者也不会生效。

### Q4: 如何批量更新多个网站的配置？

**A**: 编写脚本循环调用API。

**示例**:
```go
websites := []string{"site1.com", "site2.com", "site3.com"}
for _, site := range websites {
    config, _ := getWAFConfigByWebsite(site)
    config.CmdInjectionEnabled = false
    config.FileInclusionEnabled = false
    updateWAFConfig(config.ID, config)
}
```

### Q5: 模块开关会影响性能吗？

**A**: 会的。开启的模块越多，性能开销越大。

**性能对比**（估算）:
- 全关闭: 基准性能（100%）
- 仅CC+UA: ~98%
- 标准模式（6个模块）: ~92%
- 全开启: ~85%

**建议**: 根据实际需求选择，不要盲目开启所有模块。

---

## 数据库迁移

如果数据库中已有旧的WAF配置记录，需要添加新字段的默认值：

```sql
-- 为现有记录添加默认值
ALTER TABLE waf_configs
ADD COLUMN IF NOT EXISTS cc_enabled BOOLEAN DEFAULT TRUE,
ADD COLUMN IF NOT EXISTS sqli_enabled BOOLEAN DEFAULT TRUE,
ADD COLUMN IF NOT EXISTS xss_enabled BOOLEAN DEFAULT TRUE,
ADD COLUMN IF NOT EXISTS path_traversal_enabled BOOLEAN DEFAULT TRUE,
ADD COLUMN IF NOT EXISTS cmd_injection_enabled BOOLEAN DEFAULT TRUE,
ADD COLUMN IF NOT EXISTS file_inclusion_enabled BOOLEAN DEFAULT TRUE,
ADD COLUMN IF NOT EXISTS ua_check_enabled BOOLEAN DEFAULT TRUE,
ADD COLUMN IF NOT EXISTS adaptive_learning BOOLEAN DEFAULT TRUE,
ADD COLUMN IF NOT EXISTS ip_profile_enabled BOOLEAN DEFAULT TRUE;

-- 更新现有记录
UPDATE waf_configs SET
  cc_enabled = COALESCE(cc_enabled, TRUE),
  sqli_enabled = COALESCE(sqli_enabled, TRUE),
  xss_enabled = COALESCE(xss_enabled, TRUE),
  path_traversal_enabled = COALESCE(path_traversal_enabled, TRUE),
  cmd_injection_enabled = COALESCE(cmd_injection_enabled, TRUE),
  file_inclusion_enabled = COALESCE(file_inclusion_enabled, TRUE),
  ua_check_enabled = COALESCE(ua_check_enabled, TRUE),
  adaptive_learning = COALESCE(adaptive_learning, TRUE),
  ip_profile_enabled = COALESCE(ip_profile_enabled, TRUE);
```

---

## 总结

通过模块开关控制系统，您可以：

✅ **精细化管理**: 为每个网站定制最适合的安全策略
✅ **性能优化**: 关闭不需要的模块以提升性能
✅ **灵活调整**: 根据业务需求动态调整防护强度
✅ **实时监控**: 随时查看和调整模块状态

**最佳实践**:
1. 新网站先使用"标准防护模式"
2. 根据实际攻击情况逐步调整
3. 定期审查日志，优化配置
4. 高流量网站优先考虑性能影响

---

**文档版本**: v1.0
**最后更新**: 2026-04-17
**维护者**: MyPanel Team
