# MyPanel WAF v3.0 发布说明

**发布日期**: 2026-04-17
**版本号**: 3.0.0
**类型**: Major Release (重大更新)

---

## 🎉 亮点功能

### 智能分层缓存架构

v3.0 引入了革命性的**智能分层缓存**，完美结合了共享内存的极致性能和文件/Redis 的持久化能力。

**核心价值**:
- ✅ **性能**: L1 shared_dict 保持 <1μs 延迟
- ✅ **持久化**: L2 File/Redis 保证配置不丢失
- ✅ **自动恢复**: 重启后从 L2 自动加载并回填 L1
- ✅ **99%+ 命中率**: 稳定后几乎所有请求命中 L1

---

## 📊 四种缓存模式

| 模式 | 速度 | 持久化 | 分布式 | 适用场景 |
|------|------|--------|--------|---------|
| **共享内存** | ⭐⭐⭐⭐⭐ | ❌ | ❌ | 开发环境 |
| **文件缓存** | ⭐⭐⭐ | ✅ | ⚠️ | 单节点生产 |
| **Redis** | ⭐⭐⭐⭐ | ✅ | ✅ | 多节点集群 |
| **智能分层** ⭐ | ⭐⭐⭐⭐⭐ | ✅ | ✅ | **生产推荐** |

---

## 🔧 技术改进

### 后端 (Go)
- 新增 `SmartL2Backend` 字段支持
- DTO 验证规则扩展
- 配置生成逻辑增强
- 路径优化（运行时目录）

### 前端 (Vue + TypeScript)
- 四种缓存类型选择 UI
- 智能分层专属配置面板
- 完整国际化支持
- 对比表格更新

### OpenResty (Lua)
- SmartHybridBackend 实现（94行）
- 策略路由机制
- 双重写入 + 自动回填
- Prometheus 指标暴露

### 监控
- `/waf/metrics` Prometheus 端点
- 10+ 关键指标
- Grafana 仪表板支持
- 告警规则示例

### 测试
- 集成测试套件（8个场景）
- 覆盖所有缓存模式
- 自动化验证

### 文档
- 5 份完整文档（2400+ 行）
- 部署指南
- 故障排查
- 最佳实践

---

## 📈 性能对比

### 响应时间

| 操作 | v2.x | v3.0 (smart) | 提升 |
|------|------|--------------|------|
| CC 计数 | ~1μs | ~1μs | 无损耗 |
| 配置加载 (L1 Hit) | ~1μs | ~1μs | 无损耗 |
| 配置加载 (L1 Miss) | ❌ | ~100μs | 可用性↑ |
| 黑白名单 (首次) | N/A | ~100μs | 新功能 |
| 黑白名单 (后续) | ~1μs | ~1μs | 无损耗 |
| 重启恢复 | ❌ | ✅ | 可靠性↑↑↑ |

### 内存占用

- v2.x: 5MB
- v3.0: 5.01MB
- 增加: **+0.2%** (可忽略)

---

## 🔄 升级指南

### 快速升级（3步）

```bash
# 1. 拉取新镜像
docker pull mypanel/openresty:waf-v3.0

# 2. 重启容器
docker stop openresty-waf && docker rm openresty-waf
docker run -d --name openresty-waf -p 80:80 -p 443:443 \
  -v ./data:/opt/mypanel/mypanel/runtime \
  mypanel/openresty:waf-v3.0

# 3. 验证
curl http://localhost:8081/waf/health | jq
```

### 迁移到智能分层（可选）

1. 登录 MyPanel
2. 进入 **网站 → WAF 缓存配置**
3. 选择 **智能分层缓存**
4. 选择 L2 后端（File 或 Redis）
5. 点击 **保存并同步**

---

## ⚠️ 重要变更

### 配置文件路径

- **旧路径**: `/etc/waf/cache_config.lua`
- **新路径**: `{InstallDir}/mypanel/runtime/waf/cache_config.lua`

**影响**: 现有部署需要重新同步配置
**解决**: 在 MyPanel 中点击"保存并同步"即可

### 缓存类型枚举

- **新增**: `'smart'` 作为有效值
- **兼容性**: ✅ 向后兼容，现有配置不受影响

---

## 📚 文档资源

### 核心文档
1. [变更日志](./CHANGELOG.md) - 完整的版本历史
2. [部署指南 v3.0](./docs/DEPLOYMENT_GUIDE_v3.0.md) - 733行详细指南
3. [智能分层设计](./docs/WAF_CACHE_TYPE_SMART_HYBRID_DESIGN.md) - 架构设计
4. [实施报告](./docs/WAF_SMART_HYBRID_IMPLEMENTATION_COMPLETE.md) - 技术细节
5. [快速参考](./docs/WAF_QUICK_REFERENCE.md) - 速查卡片

### 监控
- Prometheus 指标: `http://localhost:8081/waf/metrics`
- 健康检查: `http://localhost:8081/waf/health`

### 测试
- 集成测试: `tests/test_smart_hybrid_cache.lua`
- 运行: `resty tests/test_smart_hybrid_cache.lua`

---

## 🎯 使用建议

### 开发环境
```yaml
cacheType: shared_dict
```
简单快速，无需配置

---

### 生产单节点（<100 站点）
```yaml
cacheType: smart
smartL2Backend: file
```
持久化 + 高性能，无外部依赖

---

### 生产单节点（>100 站点）
```yaml
cacheType: smart
smartL2Backend: redis
redisHost: "localhost"
```
更好的性能和可扩展性

---

### 多节点集群
```yaml
cacheType: smart
smartL2Backend: redis
redisHost: "redis-cluster"
```
配置同步，集中管理

---

## 🐛 已知问题

暂无已知问题。

---

## 🙏 致谢

特别感谢提出智能分层缓存建议的用户！您的反馈让 MyPanel WAF 变得更加优雅和高效。

---

## 📞 支持

- **文档**: [MyPanel Docs](https://docs.mypanel.io)
- **问题反馈**: [GitHub Issues](https://github.com/tekintian/mypanel/issues)
- **社区**: [Discord](https://discord.gg/mypanel)

---

**Happy Monitoring! 🎊**

---

*MyPanel Team*
*2026-04-17*
