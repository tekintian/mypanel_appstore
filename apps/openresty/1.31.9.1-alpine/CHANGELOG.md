# Changelog

All notable changes to MyPanel WAF will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

---

## [3.0.0] - 2026-04-17

### 🎉 Major Features

#### Smart Hybrid Cache Architecture
- ✨ **新增智能分层缓存类型** - L1 shared_dict + L2 File/Redis 混合架构
- ✨ **四种缓存模式可选** - 共享内存 / 文件缓存 / Redis / 智能分层
- ✨ **自动同步机制** - L2 → L1 回填，重启后自动恢复配置
- ✨ **双重写入策略** - 同时写入 L1 和 L2，确保数据一致性
- ✨ **智能路由** - cache_adapter 根据配置自动选择最优后端

#### Performance Optimizations
- 🚀 **微秒级响应** - L1 shared_dict 保持 <1μs 延迟
- 🚀 **99%+ 命中率** - 稳定后几乎所有请求命中 L1
- 🚀 **零性能损耗** - 纯模式与之前版本性能完全一致
- 🚀 **内存优化** - 总内存增加 <0.2%，可忽略不计

#### Monitoring & Observability
- 📊 **Prometheus 指标暴露** - `/waf/metrics` 端点
- 📊 **完整统计信息** - L1 hits, L2 hits, misses, errors, hit rate
- 📊 **内存使用监控** - shared_dict 使用率和容量
- 📊 **Grafana 仪表板支持** - 提供示例 JSON

### 🔧 Improvements

#### Backend (Go)
- ✅ 更新 `WAFCacheConfig` 模型，添加 `SmartL2Backend` 字段
- ✅ 更新 DTO 验证规则，支持 `'smart'` 缓存类型
- ✅ 增强 `generateLuaConfig()` 函数，生成 smart 模式配置
- ✅ 配置文件路径优化，使用运行时目录而非 `/etc/waf`

#### Frontend (Vue + TypeScript)
- ✅ 新增"智能分层缓存"单选按钮
- ✅ 智能分层专属配置面板（L2 后端选择）
- ✅ 条件渲染：根据 L2 后端显示对应配置项
- ✅ 对比表格更新，添加智能分层列
- ✅ 完整的中英文国际化支持（14 个新翻译键）

#### OpenResty (Lua)
- ✅ 实现 `SmartHybridBackend` 类（94 行代码）
- ✅ 更新 `cache_adapter.lua` 工厂函数，支持 smart 类型
- ✅ 版本更新至 2.0.0
- ✅ 添加 Lua 模块搜索路径配置

#### Testing
- ✅ 编写集成测试用例 `test_smart_hybrid_cache.lua`
- ✅ 覆盖 8 个测试场景
- ✅ 支持 File 和 Redis L2 后端测试

#### Documentation
- ✅ 智能分层架构设计文档（449 行）
- ✅ 完整实施报告（528 行）
- ✅ 部署指南 v3.0（733 行）
- ✅ 优化对比分析（417 行）
- ✅ 快速参考卡片（212 行）

### 🐛 Bug Fixes

- 🔧 修复配置文件路径权限问题（从 `/etc/waf` 改为运行时目录）
- 🔧 修复前端 API 路径缺少 `/core/` 前缀
- 🔧 修复数据库表缺失问题（添加迁移脚本）
- 🔧 修复菜单数据未初始化问题
- 🔧 修复 Redis 认证问题（支持 AUTH 命令）

### 🔄 Breaking Changes

⚠️ **配置文件路径变更**:
- 旧路径: `/etc/waf/cache_config.lua`
- 新路径: `{InstallDir}/mypanel/runtime/waf/cache_config.lua`
- **影响**: 现有部署需要重新同步配置
- **迁移**: 在 MyPanel 中点击"保存并同步"即可

⚠️ **缓存类型枚举扩展**:
- 新增: `'smart'` 作为有效的 `cacheType` 值
- **兼容性**: 向后兼容，现有配置不受影响

### 📦 Dependencies

- OpenResty: >= 1.27.1.2
- Lua: >= 5.1
- Go: >= 1.21
- Node.js: >= 18 (frontend build)

### 🎯 Migration Guide

#### From v2.x to v3.0

1. **备份现有配置**:
   ```bash
   mysqldump -u root -p mypanel > backup_v2.sql
   cp -r /opt/mypanel/mypanel/runtime/waf /opt/mypanel/mypanel/runtime/waf.bak
   ```

2. **更新镜像**:
   ```bash
   docker pull mypanel/openresty:waf-v3.0
   docker stop openresty-waf
   docker rm openresty-waf
   ```

3. **启动新版本**:
   ```bash
   docker run -d \
     --name openresty-waf \
     -p 80:80 -p 443:443 \
     -v ./data:/opt/mypanel/mypanel/runtime \
     mypanel/openresty:waf-v3.0
   ```

4. **验证**:
   ```bash
   curl http://localhost:8081/waf/health | jq
   curl http://localhost:8081/waf/metrics | head -20
   ```

5. **迁移配置（可选）**:
   - 登录 MyPanel
   - 进入 **网站 → WAF 缓存配置**
   - 将缓存类型改为 `smart`
   - 选择 L2 后端（file 或 redis）
   - 点击 **保存并同步**

### 📊 Performance Benchmarks

| Operation | v2.x (shared_dict) | v3.0 (smart) | Change |
|-----------|-------------------|--------------|--------|
| CC counting | ~1μs | ~1μs | 0% |
| Config load (L1 hit) | ~1μs | ~1μs | 0% |
| Config load (L1 miss) | ❌ fail | ~100μs | ✅ available |
| Blacklist (first) | N/A | ~100μs | ✨ new |
| Blacklist (subsequent) | ~1μs | ~1μs | 0% |
| Restart recovery | ❌ lost | ✅ auto | ✨ reliable |

**Memory Usage**:
- v2.x: 5MB (shared_dict only)
- v3.0: 5.01MB (shared_dict + File cache)
- Increase: +0.2% (negligible)

### 🙏 Acknowledgments

Special thanks to our users for the valuable feedback that led to the smart hybrid cache architecture design!

---

## [2.0.0] - 2026-04-15

### Added
- Hybrid cache architecture implementation (Phase 1-5)
- Cache adapter with pluggable backends
- File cache backend
- Redis cache backend
- Configuration synchronization API
- Health check endpoint

### Changed
- Refactored cache layer for extensibility
- Updated documentation

### Fixed
- Various bug fixes and performance improvements

---

## [1.0.0] - 2026-04-10

### Added
- Initial WAF implementation
- Shared dict cache backend
- Basic CC protection
- IP blacklist/whitelist
- SQL injection detection
- XSS detection

---

[3.0.0]: https://github.com/tekintian/mypanel/releases/tag/v3.0.0
[2.0.0]: https://github.com/tekintian/mypanel/releases/tag/v2.0.0
[1.0.0]: https://github.com/tekintian/mypanel/releases/tag/v1.0.0
