# OpenResty Alpine 镜像构建指南

## 概述

本目录包含基于 `ghcr.io/tekintian/alpine:3.23` 构建的 OpenResty 1.31.9.1 镜像。这是一个真正的 Alpine Linux 实现，相比之前的 Ubuntu Focal 版本，具有更小的体积和更高的安全性。

**v3.2 更新**：
- ✅ **智能配置管理**：使用 envsubst v2.0 就地编辑，无需模板文件
- ✅ **环境变量支持**：13+ 个可配置参数，灵活调整性能和WAF设置
- ✅ **默认值语法**：`${VAR:-default}` 确保配置始终有效
- ✅ **安全替换**：只处理 `${VAR}` 格式，保护 Nginx 内置变量

## 特性

- ✅ **轻量级**: 基于 Alpine 3.23，镜像体积显著减小
- ✅ **高性能**: OpenResty 1.31.9.1 从源码编译，启用所有优化选项
- ✅ **WAF 支持**: 内置纯 Lua WAF 引擎，无需外部依赖
- ✅ **智能配置**: envsubst v2.0 就地编辑，单文件管理
- ✅ **环境变量**: 13+ 个可配置参数，灵活调整
- ✅ **OCI 标准**: 符合 OCI 镜像规范的元数据标签
- ✅ **多阶段构建**: 使用 Docker 多阶段构建，最小化最终镜像

## 文件结构

```
build/
├── Dockerfile              # Alpine 版本的 Dockerfile
├── docker-entrypoint.sh    # 智能配置初始化脚本（v3.2）
├── nginx.conf              # Nginx 主配置文件（含环境变量）
├── nginx.vh.default.conf   # 默认虚拟主机配置
├── module.json             # 模块元数据
├── waf/                    # WAF Lua 模块
│   ├── core.lua            # WAF 调度中心
│   ├── rules.lua           # 规则引擎
│   ├── cc_protection.lua   # CC 防护
│   └── ...
└── tmp/                    # 构建所需的源代码包
    ├── openresty-1.31.9.1.tar.gz
    ├── openssl-3.5.8.tar.gz
    ├── openssl-3.5.5-sess_set_get_cb_yield.patch
    ├── pcre2-10.49.tar.gz
    └── ...
```

## 构建镜像

### 基本构建

```bash
cd /Volumes/work/projects/go/mypanel/mypanel/appstore/apps/openresty/1.31.9.1-alpine/build
docker build --rm -t tekintian/openresty:1.31.9.1-alpine .
```

### 切换 apk 软件源

默认使用 Alpine 官方 CDN（`dl-cdn.alpinelinux.org`，海外直连最快），构建脚本通过 `--apk-mirror` 指定国内镜像源：

```bash
./build.sh --apk-mirror mirrors.aliyun.com
```

### 指定构建参数

```bash
docker build \
  --build-arg RESTY_J=4 \
  --rm \
  -t tekintian/openresty:1.31.9.1-alpine \
  .
```

## 镜像信息

### 基础镜像
- **名称**: `ghcr.io/tekintian/alpine:3.23`
- **大小**: ~5.6 MB（基础层）

### 最终镜像
- **预计大小**: ~150 MB
- **OpenResty 版本**: 1.31.9.1
- **OpenSSL 版本**: 3.5.8（复用 3.5.5 的 sess_set_get_cb_yield 补丁）
- **PCRE2 版本**: 10.49
- **LuaRocks 版本**: 3.12.2

### 包含的模块

#### Nginx 核心模块
- http_ssl_module
- http_v2_module
- http_v3_module
- http_realip_module
- http_stub_status_module
- http_sub_module
- http_gzip_static_module
- http_image_filter_module (dynamic)
- http_geoip_module (dynamic)
- http_xslt_module (dynamic)
- stream_ssl_module
- stream_ssl_preread_module

#### Lua 相关
- LuaJIT 2.1
- lua-resty-core
- lua-resty-lrucache
- LuaRocks 包管理器

#### WAF 模块
- `/usr/local/openresty/lualib/waf/core.lua` - WAF 调度中心
- `/usr/local/openresty/lualib/waf/rules.lua` - 规则引擎
- `/usr/local/openresty/lualib/waf/cc_protection.lua` - CC 防护
- `/usr/local/openresty/lualib/waf/ip_manager.lua` - IP 管理
- `/usr/local/openresty/lualib/waf/config_sync.lua` - 配置同步 API

## 运行容器

### 基本运行

```bash
docker run -d \
  --name openresty \
  -p 80:80 \
  -p 443:443 \
  -p 8081:8081 \
  tekintian/openresty:1.31.9.1-alpine
```

### 挂载配置文件

```bash
docker run -d \
  --name openresty \
  -p 80:80 \
  -p 443:443 \
  -v /path/to/nginx.conf:/usr/local/openresty/nginx/conf/nginx.conf:ro \
  -v /path/to/sites:/etc/nginx/conf.d:ro \
  -v /path/to/waf:/usr/local/openresty/lualib/waf:ro \
  tekintian/openresty:1.31.9.1-alpine
```

### 环境变量

#### 性能配置

| 变量名 | 默认值 | 说明 |
|--------|--------|------|
| `WORKER_PROCESSES` | `auto` | Worker 进程数 |
| `WORKER_CONNECTIONS` | `1024` | 单 worker 最大连接数 |
| `KEEPALIVE_TIMEOUT` | `65` | Keepalive 超时（秒） |

#### WAF 配置

| 变量名 | 默认值 | 说明 |
|--------|--------|------|
| `WAF_CACHE_SIZE` | `5m` | WAF 共享内存大小 |
| `WAF_API_LISTEN` | `127.0.0.1:8081` | WAF API 监听地址 |
| `WAF_API_SERVER_NAME` | `localhost` | WAF API 服务器名 |

#### 压缩配置

| 变量名 | 默认值 | 说明 |
|--------|--------|------|
| `REST_BROTLI_STATUS` | `on` | Brotli 压缩开关 |
| `REST_BROTLI_COMP_LEVEL` | `6` | Brotli 压缩级别 (1-11) |
| `REST_GZIP_STATUS` | `on` | Gzip 压缩开关 |
| `REST_GZIP_COMP_LEVEL` | `6` | Gzip 压缩级别 (1-9) |

#### 安全配置

| 变量名 | 默认值 | 说明 |
|--------|--------|------|
| `SERVER_TOKENS` | `off` | 显示服务器版本 |
| `CLIENT_MAX_BODY_SIZE` | `10m` | 请求体大小限制 |

**使用示例**:

```bash
docker run -d \
  --name openresty \
  -p 80:80 \
  -e WORKER_PROCESSES=auto \
  -e WAF_CACHE_SIZE=10m \
  -e SERVER_TOKENS=off \
  tekintian/openresty:1.31.9.1-alpine
```

**注意**: 所有变量都支持 `${VAR:-default}` 语法，未设置时使用默认值。

## WAF 管理 API

镜像内置 WAF 配置同步 API，监听在 `127.0.0.1:8081`：

### 同步配置

```bash
curl -X POST http://localhost:8081/waf/config/sync \
  -H "Content-Type: application/json" \
  -d '{
    "site_id": "example_com",
    "config": {
      "enabled": true,
      "mode": "defense",
      "cc_enabled": true,
      "cc_limit": 60,
      "blacklists": ["192.168.1.100"]
    }
  }'
```

### 清除缓存

```bash
curl http://localhost:8081/waf/config/clear?site_id=example_com
```

## 健康检查

镜像内置健康检查，每 30 秒检查一次：

```bash
docker inspect --format='{{.State.Health.Status}}' openresty
```

## 注意事项

### 1. musl libc vs glibc

Alpine 使用 musl libc，某些为 glibc 编译的二进制文件可能不兼容。如果需要，可以安装 `gcompat` 包：

```dockerfile
RUN apk add --no-cache gcompat
```

### 2. 时区设置

Alpine 默认使用 UTC。如需更改时区：

```dockerfile
ENV TZ=Asia/Shanghai
RUN apk add --no-cache tzdata && \
    ln -snf /usr/share/zoneinfo/$TZ /etc/localtime && \
    echo $TZ > /etc/timezone
```

### 3. 性能优化

生产环境建议调整 worker 进程数：

```nginx
worker_processes auto;
worker_rlimit_nofile 65535;

events {
    worker_connections 65535;
    use epoll;
    multi_accept on;
}
```

## 故障排查

### 查看日志

```bash
docker logs -f openresty
```

### 进入容器调试

```bash
docker exec -it openresty sh
```

### 测试配置

```bash
docker exec openresty openresty -t
```

### 重载配置

```bash
docker exec openresty openresty -s reload
```

## 更新历史

- **2026-11-23 (1.31.9.1)**:
  - OpenResty 升级至 1.31.9.1（含 10 项上游 Nginx 安全修复）
  - OpenSSL 升级至 3.5.8，复用官方 3.5.5 的 sess_set_get_cb_yield 补丁
  - PCRE2 升级至 10.49
  - 基础镜像更新至 ghcr.io/tekintian/alpine:3.23
- **2026-04-19 (v3.2)**:
  - 智能配置管理：使用 envsubst v2.0 就地编辑
  - 删除冗余模板文件，单文件管理
  - 新增 13+ 个环境变量支持
  - 默认值语法 `${VAR:-default}`
  - 安全替换：只处理 `${VAR}` 格式
- **2026-04-16**: 初始 Alpine 版本，基于 tekintian/alpine:3.20
  - 使用纯 Lua WAF 引擎
  - 采用多阶段构建，优化镜像大小
  - 添加完整的 OCI 元数据标签

## 相关文档

- [OpenResty 官方文档](https://openresty.org/en/docs.html)
- [Alpine Linux 文档](https://wiki.alpinelinux.org/)
- [WAF 实施文档](../../../../../docs/archive/WAF_IMPLEMENTATION.md)

## 许可证

BSD-2-Clause

## 维护者

MyPanel Team <tekintian@gmail.com>
