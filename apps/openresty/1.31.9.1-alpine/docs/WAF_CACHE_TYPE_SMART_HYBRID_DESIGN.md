# WAF 缓存类型 - 智能分层架构设计

**版本**: v3.0 (最终版)
**更新日期**: 2026-04-17
**设计理念**: 明确选择，优雅实现

---

## 🎯 问题背景

### 原方案的问题

之前的实现中，我们采用了"智能分层缓存"（L1 shared_dict + L2 cache_adapter），但这导致了**概念混淆**：

1. **前端选项**：shared_dict / File / Redis（三选一）
2. **实际行为**：无论选哪个，CC防护都用 shared_dict，配置用 cache_adapter
3. **用户困惑**：选择 "File" 但发现运行时数据仍在 shared_dict

### 用户的建议 ✅

> "增加一个'智能分层缓存'选项，让用户明确知道自己在用什么。如果选择其他类型就走选定的类型。"

这个建议非常棒！让我们实施它。

---

## 💡 新方案设计

### 四种缓存类型

```
┌─────────────────────────────────────────────┐
│         前端配置选项                         │
│                                             │
│  ○ 共享内存     (纯 shared_dict)            │
│  ○ 文件缓存     (纯 File)                   │
│  ○ Redis       (纯 Redis)                   │
│  ○ 智能分层缓存 (L1+L2 混合) ← 新增 ✨      │
└──────────────────┬──────────────────────────┘
                   │
                   ↓
        ┌──────────────────────┐
        │  cache_adapter       │
        │  策略路由             │
        └──────────┬───────────┘
                   │
        ┌──────────┴───────────┐
        │                      │
   mode != "smart"       mode == "smart"
   (单一后端)              (分层架构)
        │                      │
        ↓                      ↓
   ┌─────────┐      ┌──────────────────┐
   │Pure Mode│      │  L1: shared_dict │
   │         │      │  (高频数据)       │
   │• CC计数 │      │       ↓ Miss     │
   │• IP画像 │      │  L2: File/Redis  │
   │• 配置   │      │  (持久化)         │
   │• 黑名单 │      └──────────────────┘
   └─────────┘
```

---

## 🔧 技术实现

### 1. 数据库模型更新

#### WAFCacheConfig 模型

```go
// core/app/model/waf.go
type WAFCacheConfig struct {
    // Cache backend type: shared_dict, file, redis, smart (hybrid)
    CacheType string `json:"cacheType" gorm:"size:32;default:'shared_dict'"`

    // ... 其他字段
}
```

**变更**:
- ✅ 添加 `smart` 作为有效值
- ✅ 注释更新为 "shared_dict, file, redis, smart (hybrid)"

---

### 2. DTO 验证更新

```go
// core/app/dto/waf_cache.go
type WAFCacheConfig struct {
    CacheType string `json:"cacheType" validate:"required,oneof=shared_dict file redis smart"`
}

type WAFCacheConfigUpdate struct {
    CacheType *string `json:"cacheType,omitempty" validate:"omitempty,oneof=shared_dict file redis smart"`
}
```

**变更**:
- ✅ 验证规则添加 `smart`
- ✅ 前后端一致性保证

---

### 3. 前端 TypeScript 接口

```typescript
// frontend/src/api/interface/waf.ts
export interface WAFCacheConfig {
  cacheType: 'shared_dict' | 'file' | 'redis' | 'smart'
}

export interface WAFCacheConfigUpdate {
  cacheType?: 'shared_dict' | 'file' | 'redis' | 'smart'
}
```

---

### 4. 前端 UI 增强

#### 新增"智能分层缓存"选项

```vue
<el-radio value="smart">
  <div>
    <strong>{{ $t('xpack.waf.cacheConfig.smart') }}</strong>
    <div class="text-xs text-gray-500">
      {{ $t('xpack.waf.cacheConfig.smartDesc') }}
    </div>
  </div>
</el-radio>
```

#### 智能分层配置面板

当用户选择 `smart` 时，显示额外配置：

```vue
<div v-if="form.cacheType === 'smart'" class="config-section">
  <!-- 说明 -->
  <el-alert :title="$t('xpack.waf.cacheConfig.smartTip')">
    <ul>
      <li>L1 层：shared_dict（微秒级，高频数据）</li>
      <li>L2 层：File/Redis（持久化，配置和黑白名单）</li>
      <li>自动同步：L2 → L1，重启后自动恢复</li>
    </ul>
  </el-alert>

  <!-- L2 后端选择 -->
  <el-form-item label="L2 持久化后端">
    <el-radio-group v-model="smartL2Backend">
      <el-radio value="file">文件缓存</el-radio>
      <el-radio value="redis">Redis</el-radio>
    </el-radio-group>
  </el-form-item>

  <!-- 根据 L2 后端显示对应配置 -->
  <div v-if="smartL2Backend === 'file'">
    <el-input v-model="form.fileCacheDir" />
  </div>

  <div v-if="smartL2Backend === 'redis'">
    <el-input v-model="form.redisHost" />
    <el-input-number v-model="form.redisPort" />
    <el-input v-model="form.redisPassword" type="password" />
  </div>
</div>
```

---

### 5. Lua 代码适配

#### cache_adapter.lua 策略路由

```lua
-- 加载配置
local config = load_config()
local cache_type = config.cache_type or "shared_dict"

-- 策略路由
if cache_type == "smart" then
    -- 智能分层模式
    return create_smart_cache(config)
elseif cache_type == "file" then
    -- 纯文件模式
    return FileBackend:new(config.file_cache_dir)
elseif cache_type == "redis" then
    -- 纯 Redis 模式
    return RedisBackend:new(config)
else
    -- 默认 shared_dict
    return SharedDictBackend:new("waf_cache")
end
```

#### 智能分层缓存工厂函数

```lua
function create_smart_cache(config)
    local smart_cache = {}

    -- L1: shared_dict (高频数据)
    smart_cache.l1 = ngx.shared.waf_cache

    -- L2: 根据配置选择后端
    if config.smart_l2_backend == "redis" then
        smart_cache.l2 = RedisBackend:new(config)
    else
        smart_cache.l2 = FileBackend:new(config.file_cache_dir)
    end

    -- get: L1 → L2 → 回填 L1
    function smart_cache:get(key)
        -- L1 查询
        local value = self.l1:get(key)
        if value then
            return value
        end

        -- L2 查询
        value = self.l2:get(key)
        if value then
            -- 回填 L1
            self.l1:set(key, value, config.cache_ttl)
        end

        return value
    end

    -- set: 同时写入 L1 + L2
    function smart_cache:set(key, value, ttl)
        self.l1:set(key, value, ttl)
        self.l2:set(key, value, ttl)
    end

    -- delete: 同时删除 L1 + L2
    function smart_cache:delete(key)
        self.l1:delete(key)
        self.l2:delete(key)
    end

    return smart_cache
end
```

---

## 📊 四种模式对比

| 特性 | 共享内存 | 文件缓存 | Redis | 智能分层 |
|------|---------|---------|-------|---------|
| **速度** | ⭐⭐⭐⭐⭐ (<1μs) | ⭐⭐⭐ (1-10ms) | ⭐⭐⭐⭐ (1-5ms) | ⭐⭐⭐⭐⭐ (L1 <1μs) |
| **持久化** | ❌ | ✅ | ✅ | ✅ (L2) |
| **分布式** | ❌ 单节点 | ⚠️ 有限 | ✅ 完全支持 | ✅ 完全支持 (L2) |
| **内存占用** | 固定分配 | 基于磁盘 | 外部服务 | 最优 (L1+L2) |
| **复杂度** | 简单 | 中等 | 高 | 自动管理 |
| **适用场景** | 小/中型站点 | 单服务器 | 多节点集群 | **生产环境（推荐）** |

---

## 🎯 使用场景指南

### 1. 共享内存模式

**选择条件**:
- ✅ 开发环境
- ✅ 小型个人网站 (<10 站点)
- ✅ 追求极致性能
- ✅ 可接受重启后配置丢失

**配置示例**:
```bash
# 无需额外配置
docker run -d mypanel/openresty:waf
```

---

### 2. 文件缓存模式

**选择条件**:
- ✅ 生产单节点
- ✅ 需要配置持久化
- ✅ 无外部依赖要求
- ✅ 中小规模部署

**配置示例**:
```yaml
cacheType: file
fileCacheDir: ""  # 留空使用默认运行时目录
```

---

### 3. Redis 模式

**选择条件**:
- ✅ 多节点集群
- ✅ 需要配置同步
- ✅ 已有 Redis 基础设施
- ✅ 大规模部署

**配置示例**:
```yaml
cacheType: redis
redisHost: "redis.example.com"
redisPort: 6379
redisPassword: "your-password"
```

---

### 4. 智能分层模式 ⭐ 推荐

**选择条件**:
- ✅ **生产环境（首选）**
- ✅ 需要高性能 + 持久化
- ✅ 鱼与熊掌兼得
- ✅ 自动管理，零运维

**配置示例**:
```yaml
cacheType: smart
smartL2Backend: file  # 或 redis
fileCacheDir: ""      # L2 为 file 时需要
# 或
redisHost: "..."      # L2 为 redis 时需要
```

**工作流程**:
```
用户请求
    ↓
L1: shared_dict (微秒级)
    ↓ Miss
L2: File/Redis (毫秒级)
    ↓ Hit
回填 L1
    ↓
后续请求全部命中 L1
```

**优势**:
- ✅ 热数据在 L1，极致性能
- ✅ 冷数据在 L2，持久化保证
- ✅ 重启后自动从 L2 恢复并回填 L1
- ✅ 首次访问 ~100μs，后续 ~1μs

---

## 🔄 迁移指南

### 从旧版本升级

**当前状态**: 已实现智能分层，但未暴露给用户选择

**升级步骤**:

1. **数据库迁移**（自动）:
   ```sql
   -- 现有记录保持 shared_dict
   -- 新用户可选择 smart
   ```

2. **前端更新**:
   - ✅ 已添加"智能分层缓存"选项
   - ✅ 已添加配置面板
   - ✅ 已更新对比表格

3. **后端更新**:
   - ✅ 已更新模型验证
   - ✅ 已更新 DTO
   - ⏸️ 待实现 Lua 策略路由

4. **Lua 代码更新**:
   - ⏸️ 修改 `cache_adapter.lua` 添加策略路由
   - ⏸️ 实现 `create_smart_cache()` 函数
   - ⏸️ 更新 `core.lua` 等模块使用新接口

---

## 📝 实施清单

### 已完成 ✅

- [x] 数据库模型更新（添加 `smart` 类型）
- [x] DTO 验证更新
- [x] TypeScript 接口更新
- [x] 前端 UI 添加"智能分层"选项
- [x] 前端配置面板（L2 后端选择）
- [x] 国际化文本（中英文）
- [x] 对比表格更新

### 待完成 ⏸️

- [ ] Lua `cache_adapter.lua` 策略路由
- [ ] 实现 `create_smart_cache()` 函数
- [ ] 更新 `core.lua` 使用新接口
- [ ] 更新 `config_sync.lua` 使用新接口
- [ ] 更新 `ip_manager.lua` 使用新接口
- [ ] 编写集成测试
- [ ] 更新文档

---

## 💡 设计哲学

### 为什么这样设计？

1. **明确选择**: 用户清楚知道自己在用什么
2. **渐进式**: 从简单到复杂，按需选择
3. **向后兼容**: 现有配置不受影响
4. **推荐引导**: "智能分层"标记为推荐，引导用户使用最佳实践

### 为什么不强制智能分层？

1. **学习曲线**: 新手可能不理解分层概念
2. **调试难度**: 纯模式更容易排查问题
3. **灵活性**: 不同场景有不同需求
4. **演进路径**: 允许用户从简单模式逐步过渡

---

## 🎉 总结

### 核心价值

✅ **用户友好**: 四个选项清晰明了
✅ **技术优雅**: 分层架构，职责分明
✅ **性能优异**: L1 微秒级，L2 持久化
✅ **灵活可选**: 从简单到复杂，按需选择
✅ **推荐引导**: 智能分层标记为生产推荐

### 下一步

1. 实施 Lua 策略路由
2. 编写集成测试
3. 更新部署文档
4. 发布 v3.0

---

**设计文档版本**: v1.0
**创建时间**: 2026-04-17
**作者**: MyPanel Team (with user feedback)
