# WAF 混合缓存架构 - 快速参考

**版本**: v2.0 | **状态**: ✅ 生产就绪

---

## 🚀 一分钟上手

### 默认部署（零配置）

```bash
docker run -d mypanel/openresty:waf
# 自动使用 shared_dict，无需任何配置
```

### 启用持久化

1. 前端: "网站 → WAF 缓存配置"
2. 选择: "文件缓存" 或 "Redis"
3. 点击: "保存并同步"
4. 完成！✅

---

## 📁 核心文件

```
build/waf/
├── core.lua                  # WAF 引擎（已集成 cache_adapter）
├── config_sync.lua           # 配置同步（已集成 cache_adapter）
├── ip_manager.lua            # IP 管理（双重写入）
├── cc_protection.lua         # CC 防护（shared_dict）
├── adaptive_learning.lua     # 自适应学习（shared_dict）
├── rules.lua                 # 规则引擎（无状态）
└── lib/
    └── cache_adapter.lua     # 缓存适配器（统一接口）
```

---

## 🔧 配置路径

### 优先级

```
WAF_CACHE_CONFIG_PATH
  ↓
{MYPANEL_RUNTIME_DIR}/mypanel/runtime/waf/cache_config.lua
  ↓
/etc/waf/cache_config.lua (兼容)
```

### 示例

```bash
# 自定义路径
export WAF_CACHE_CONFIG_PATH=/opt/custom/waf/config.lua

# 自定义运行时目录
export MYPANEL_RUNTIME_DIR=/opt/mypanel
```

---

## 📊 缓存分层

```
L1: shared_dict (微秒级)
  • CC 计数器
  • IP 画像
  • 攻击统计

L2: cache_adapter (毫秒级)
  • 站点配置
  • 黑白名单
  • 后端: shared_dict / File / Redis
```

---

## 🔍 健康检查

```bash
curl http://localhost:8081/waf/health | jq
```

**返回**:
```json
{
  "status": "ok",
  "cache_type": "shared_dict",
  "shared_dict": {
    "used": 1048576,
    "free": 4194304,
    "capacity": 5242880
  },
  "backend_stats": {
    "hits": 1523,
    "misses": 42,
    "errors": 0
  }
}
```

---

## ⚙️ API 端点

| 端点 | 方法 | 说明 |
|------|------|------|
| `/waf/config/sync` | POST | 同步配置 |
| `/waf/config/clear?site_id=xxx` | GET | 清除缓存 |
| `/waf/health` | GET | 健康检查 |

---

## 🐛 故障排查

### 配置未持久化

```bash
# 检查配置文件
ls -la .runtime/mypanel/runtime/waf/cache_config.lua

# 检查内容
cat .runtime/mypanel/runtime/waf/cache_config.lua
```

### 性能下降

```bash
# 检查缓存命中率
curl http://localhost:8081/waf/health | jq '.backend_stats'

# 正常: hits >> misses
# 异常: misses 过高 → 检查 L2 后端
```

### 黑名单未生效

```bash
# 查看 WAF 日志
tail -f .runtime/core.log | grep WAF

# 清除缓存重试
curl "http://localhost:8081/waf/config/clear?site_id=example_com"
```

---

## 📈 监控指标

| 指标 | 位置 | 告警阈值 |
|------|------|---------|
| shared_dict 使用率 | `/waf/health` | > 80% |
| cache_adapter 命中率 | `/waf/health` | < 90% |
| backend errors | `/waf/health` | > 0 |

---

## 🎯 最佳实践

### 选择缓存后端

| 场景 | 推荐 | 理由 |
|------|------|------|
| 开发 | shared_dict | 简单 |
| 生产单节点 | File | 持久化 |
| 生产多节点 | Redis | 分布式 |

### 调整 shared_dict 大小

```nginx
# nginx.conf
lua_shared_dict waf_cache 5m;   # <100 站点
lua_shared_dict waf_cache 20m;  # 100-500 站点
lua_shared_dict waf_cache 50m;  # >500 站点
```

---

## 🔄 升级指南

### v1.0 → v2.0

```bash
# 1. 备份
cp -r build/waf build/waf.bak

# 2. 替换文件（已完成）

# 3. 重启
docker restart openresty

# 4. 验证
curl http://localhost:8081/waf/health
```

---

## 📚 详细文档

- [最终实施方案](./WAF_HYBRID_CACHE_FINAL_IMPLEMENTATION.md)
- [优化对比](./WAF_HYBRID_CACHE_OPTIMIZATION_COMPARISON.md)
- [完整性检查](./WAF_HYBRID_CACHE_COMPLETENESS_CHECK.md)
- [架构设计](./WAF_HYBRID_CACHE_ARCHITECTURE.md)

---

**快速参考版本**: v1.0
**最后更新**: 2026-04-17
