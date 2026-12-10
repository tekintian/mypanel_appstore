# ============================================================
# OpenResty 1.27.1.2 - Alpine 3.23 Docker 构建文件
# ============================================================
# 基于 ghcr.io/tekintian/alpine:3.23 构建的轻量级 OpenResty 镜像
# 包含 WAF 防护模块和必要的 Lua 扩展
#
# 使用方法:
#   docker build --rm -t tekintian/openresty:1.27.1.2-alpine -f Dockerfile .
#
# 镜像仓库:
#   Docker Hub: https://hub.docker.com/r/tekintian/openresty
#
# 基础镜像详情：
#   Gitee: https://gitee.com/tekintian/alpine/blob/master/abuild/Dockerfile
#
# ============================================================

# ============================================================
# Stage 1: 构建阶段 - 编译 OpenResty (Alpine 3.23)
# ============================================================
FROM ghcr.io/tekintian/alpine:3.23 AS builder

LABEL maintainer="MyPanel Team <tekintian@gmail.com>"
LABEL name="openresty"
LABEL version="1.27.1.2"

# OCI 标准化元信息
LABEL org.opencontainers.image.authors="MyPanel Team <tekintian@gmail.com>"
LABEL org.opencontainers.image.source="https://github.com/tekintian/mypanel"
LABEL org.opencontainers.image.url="https://tekin.cn"
LABEL org.opencontainers.image.documentation="https://github.com/tekintian/mypanel/tree/master/appstore/apps/openresty"
LABEL org.opencontainers.image.title="OpenResty 1.27.1.2 (Alpine)"
LABEL org.opencontainers.image.description="OpenResty 1.27.1.2 基于 Alpine 3.23 构建，包含 WAF 防护模块"
LABEL org.opencontainers.image.licenses="BSD-2-Clause"
LABEL org.opencontainers.image.vendor="MyPanel"
LABEL org.opencontainers.image.base.name="ghcr.io/tekintian/alpine:3.23"
LABEL org.opencontainers.image.keywords="openresty,nginx,lua,waf,alpine,web-server"

# Build Arguments
ARG RESTY_VERSION="1.27.1.2"
ARG RESTY_LUAROCKS_VERSION="3.12.2"
ARG RESTY_OPENSSL_VERSION="3.4.1"
# OpenSSL 补丁版本：官方 patches 目录按此版本号命名，可与 OpenSSL 版本不同
ARG RESTY_OPENSSL_PATCH_VERSION="3.4.1"
ARG RESTY_PCRE_VERSION="10.47"
ARG RESTY_MAXMINDDB_VERSION="1.13.3"
ARG RESTY_J="4"

# 软件源域名：默认 Alpine 官方 CDN（海外服务器直连最快）；
# 国内构建可传 --build-arg APK_MIRROR=mirrors.aliyun.com
ARG APK_MIRROR="dl-cdn.alpinelinux.org"
# ngx_brotli 仓库地址：海外默认 GitHub 官方仓库，国内可改为 gitee 镜像
ARG NGX_BROTLI_REPO="https://github.com/google/ngx_brotli.git"

ENV PATH=/usr/local/openresty/nginx/sbin:/usr/local/openresty/bin:$PATH

WORKDIR /build

# 复制构建文件（如果存在）
COPY tmp/ /tmp/build-files/

# 复制自定义首页文件
COPY html/ /tmp/custom-html/

# 自动下载缺失的依赖：tmp/ 已预下载时本段整体跳过，此处仅作兜底。
# 兜底下载同样必须带重试——构建期网络抖动会直接毁掉整次编译进度。
RUN set -eu; \
    mkdir -p /tmp/build-files; \
    cd /tmp/build-files; \
    dl() { \
        url="$1"; out="$2"; \
        [ -s "$out" ] && return 0; \
        n=0; \
        while [ "$n" -lt 3 ]; do \
            n=$((n+1)); \
            echo "Downloading $out ($n/3)..."; \
            if wget -q -T 60 --tries=1 -O "$out" "$url" && [ -s "$out" ]; then return 0; fi; \
            rm -f "$out"; \
            sleep 2; \
        done; \
        echo "FAILED: $url"; \
        return 1; \
    }; \
    dl "https://openresty.org/download/openresty-${RESTY_VERSION}.tar.gz" "openresty-${RESTY_VERSION}.tar.gz"; \
    dl "https://github.com/openssl/openssl/releases/download/openssl-${RESTY_OPENSSL_VERSION}/openssl-${RESTY_OPENSSL_VERSION}.tar.gz" "openssl-${RESTY_OPENSSL_VERSION}.tar.gz"; \
    dl "https://raw.githubusercontent.com/openresty/openresty/master/patches/openssl-${RESTY_OPENSSL_PATCH_VERSION}-sess_set_get_cb_yield.patch" "openssl-${RESTY_OPENSSL_PATCH_VERSION}-sess_set_get_cb_yield.patch"; \
    dl "https://github.com/PCRE2Project/pcre2/releases/download/pcre2-${RESTY_PCRE_VERSION}/pcre2-${RESTY_PCRE_VERSION}.tar.gz" "pcre2-${RESTY_PCRE_VERSION}.tar.gz"; \
    dl "https://luarocks.org/releases/luarocks-${RESTY_LUAROCKS_VERSION}.tar.gz" "luarocks-${RESTY_LUAROCKS_VERSION}.tar.gz"

# 安装构建依赖
RUN set -eu; \
    sed -i -E "s#(https?://)[^/]+#\1${APK_MIRROR}#g" /etc/apk/repositories; \
    echo "apk 源: ${APK_MIRROR}"; \
    apk update; \
    apk add --no-cache --virtual .build-deps \
        build-base \
        coreutils \
        curl \
        gd-dev \
        geoip-dev \
        libxslt-dev \
        linux-headers \
        make \
        perl-dev \
        readline-dev \
        zlib-dev \
        openssl-dev \
        pcre2-dev \
        git \
        tar \
        unzip \
        wget \
        patch \
        cmake \
        brotli-dev \
    && apk add --no-cache \
        gd \
        geoip \
        libxslt \
        perl \
        readline \
        zlib \
        openssl \
        pcre2; \
    # 克隆 ngx_brotli（需要 git）：config 与 deps/brotli 子模块缺一不可，
    # 只判目录存在会把「克隆成功但子模块没拉下来」的半成品带进编译阶段。
    cd /tmp/build-files; \
    dl() { \
        url="$1"; out="$2"; \
        [ -s "$out" ] && return 0; \
        n=0; \
        while [ "$n" -lt 3 ]; do \
            n=$((n+1)); \
            echo "Downloading $out ($n/3)..."; \
            if wget -q -T 60 --tries=1 -O "$out" "$url" && [ -s "$out" ]; then return 0; fi; \
            rm -f "$out"; \
            sleep 2; \
        done; \
        echo "FAILED: $url"; \
        return 1; \
    }; \
    if [ ! -f ngx_brotli/config ] || [ ! -d ngx_brotli/deps/brotli ]; then \
        n=0; \
        while [ "$n" -lt 3 ]; do \
            n=$((n+1)); \
            echo "Cloning ngx_brotli from ${NGX_BROTLI_REPO} ($n/3)..."; \
            rm -rf ngx_brotli; \
            if git clone --recursive --depth 1 "${NGX_BROTLI_REPO}" ngx_brotli \
               && [ -f ngx_brotli/config ] && [ -d ngx_brotli/deps/brotli ]; then break; fi; \
            sleep 2; \
        done; \
        if [ ! -f ngx_brotli/config ] || [ ! -d ngx_brotli/deps/brotli ]; then \
            echo "FAILED: ngx_brotli clone incomplete"; exit 1; \
        fi; \
    fi; \
    # 下载 substitutions_filter 模块（如果不存在）
    dl "https://github.com/yaoweibin/ngx_http_substitutions_filter_module/archive/refs/heads/master.zip" \
       "ngx_http_substitutions_filter_module-master.zip"; \
    # 解压 substitutions_filter
    if [ ! -d ngx_http_substitutions_filter_module-master ]; then \
        echo "Extracting substitutions_filter..."; \
        unzip -q ngx_http_substitutions_filter_module-master.zip; \
    fi; \
    # 下载 RTMP 模块（如果不存在）
    dl "https://github.com/arut/nginx-rtmp-module/archive/refs/heads/master.zip" \
       "nginx-rtmp-module-master.zip"; \
    # 解压 RTMP 模块
    if [ ! -d nginx-rtmp-module-master ]; then \
        echo "Extracting RTMP module..."; \
        unzip -q nginx-rtmp-module-master.zip; \
    fi; \
    # 下载 GeoIP2 模块（如果不存在）
    dl "https://github.com/leev/ngx_http_geoip2_module/archive/refs/heads/master.zip" \
       "ngx_http_geoip2_module-master.zip"; \
    # 解压 GeoIP2 模块
    if [ ! -d ngx_http_geoip2_module-master ]; then \
        echo "Extracting GeoIP2 module..."; \
        unzip -q ngx_http_geoip2_module-master.zip; \
    fi; \
    # 下载 libmaxminddb（如果不存在）
    dl "https://github.com/maxmind/libmaxminddb/releases/download/${RESTY_MAXMINDDB_VERSION}/libmaxminddb-${RESTY_MAXMINDDB_VERSION}.tar.gz" \
       "libmaxminddb-${RESTY_MAXMINDDB_VERSION}.tar.gz"

# 编译 OpenSSL 3.x
RUN set -eu; \
    cd /tmp/build-files; \
    tar xzf openssl-${RESTY_OPENSSL_VERSION}.tar.gz; \
    cd openssl-${RESTY_OPENSSL_VERSION}; \
    echo 'Patching OpenSSL 3.x for OpenResty'; \
    patch -p1 < /tmp/build-files/openssl-${RESTY_OPENSSL_PATCH_VERSION}-sess_set_get_cb_yield.patch; \
    ./config \
        shared \
        zlib \
        --prefix=/usr/local/openresty/openssl3 \
        --libdir=lib \
        -Wl,-rpath,/usr/local/openresty/openssl3/lib \
        enable-camellia \
        enable-seed \
        enable-rfc3779 \
        enable-cms \
        enable-md2 \
        enable-rc5 \
        enable-weak-ssl-ciphers \
        enable-ssl3 \
        enable-ssl3-method \
        enable-ktls \
        enable-fips; \
    make -j${RESTY_J}; \
    make -j${RESTY_J} install_sw; \
    cd /tmp/build-files

# 编译 PCRE2
RUN set -eu; \
    cd /tmp/build-files; \
    tar xzf pcre2-${RESTY_PCRE_VERSION}.tar.gz; \
    cd pcre2-${RESTY_PCRE_VERSION}; \
    CFLAGS="-g -O3" ./configure \
        --prefix=/usr/local/openresty/pcre2 \
        --libdir=/usr/local/openresty/pcre2/lib \
        --enable-jit \
        --enable-pcre2grep-jit \
        --disable-bsr-anycrlf \
        --disable-coverage \
        --disable-ebcdic \
        --disable-fuzz-support \
        --disable-jit-sealloc \
        --disable-never-backslash-C \
        --enable-newline-is-lf \
        --enable-pcre2-8 \
        --enable-pcre2-16 \
        --enable-pcre2-32 \
        --enable-pcre2grep-callout \
        --enable-pcre2grep-callout-fork \
        --disable-pcre2grep-libbz2 \
        --disable-pcre2grep-libz \
        --disable-pcre2test-libedit \
        --enable-percent-zt \
        --disable-rebuild-chartables \
        --enable-shared \
        --disable-static \
        --disable-silent-rules \
        --enable-unicode \
        --disable-valgrind; \
    CFLAGS="-g -O3" make -j${RESTY_J}; \
    CFLAGS="-g -O3" make -j${RESTY_J} install; \
    cd /tmp/build-files

# 编译 libmaxminddb (GeoIP2 依赖)
RUN set -eu; \
    cd /tmp/build-files; \
    if [ -f libmaxminddb-${RESTY_MAXMINDDB_VERSION}.tar.gz ]; then \
        echo "Compiling libmaxminddb..."; \
        tar xzf libmaxminddb-${RESTY_MAXMINDDB_VERSION}.tar.gz; \
        cd libmaxminddb-${RESTY_MAXMINDDB_VERSION}; \
        ./configure \
            --prefix=/usr/local/openresty/maxminddb \
            --libdir=/usr/local/openresty/maxminddb/lib \
            --enable-shared \
            --disable-static; \
        make -j${RESTY_J}; \
        make -j${RESTY_J} install; \
        cd /tmp/build-files; \
    else \
        echo "libmaxminddb not found, skipping compilation"; \
    fi

# 编译 OpenResty
RUN set -eu; \
    cd /tmp/build-files; \
    tar xzf openresty-${RESTY_VERSION}.tar.gz; \
    cd openresty-${RESTY_VERSION}; \
    ./configure \
        -j${RESTY_J} \
        --with-compat \
        --without-http_rds_json_module \
        --without-http_rds_csv_module \
        --without-lua_rds_parser \
        --without-mail_pop3_module \
        --without-mail_imap_module \
        --without-mail_smtp_module \
        --with-http_addition_module \
        --with-http_auth_request_module \
        --with-http_dav_module \
        --with-http_flv_module \
        --with-http_geoip_module=dynamic \
        --with-http_gunzip_module \
        --with-http_gzip_static_module \
        --with-http_image_filter_module=dynamic \
        --with-http_mp4_module \
        --with-http_random_index_module \
        --with-http_realip_module \
        --with-http_secure_link_module \
        --with-http_slice_module \
        --with-http_ssl_module \
        --with-http_stub_status_module \
        --with-http_sub_module \
        --with-http_v2_module \
        --with-http_v3_module \
        --with-http_xslt_module=dynamic \
        --with-md5-asm \
        --with-sha1-asm \
        --with-stream \
        --with-stream_ssl_module \
        --with-stream_ssl_preread_module \
        --with-stream_realip_module \
        --with-threads \
        --with-pcre \
        --with-cc-opt='-DNGX_LUA_ABORT_AT_PANIC -I/usr/local/openresty/pcre2/include -I/usr/local/openresty/openssl3/include -I/usr/local/openresty/maxminddb/include' \
        --with-ld-opt='-L/usr/local/openresty/pcre2/lib -L/usr/local/openresty/openssl3/lib -L/usr/local/openresty/maxminddb/lib -Wl,-rpath,/usr/local/openresty/pcre2/lib:/usr/local/openresty/openssl3/lib:/usr/local/openresty/maxminddb/lib' \
        --with-luajit-xcflags='-DLUAJIT_NUMMODE=2 -DLUAJIT_ENABLE_LUA52COMPAT' \
        --with-pcre-jit \
        --add-module=/tmp/build-files/ngx_brotli \
        --add-module=/tmp/build-files/ngx_http_substitutions_filter_module-master \
        --add-module=/tmp/build-files/nginx-rtmp-module-master \
        --add-module=/tmp/build-files/ngx_http_geoip2_module-master; \
    make -j${RESTY_J}; \
    make -j${RESTY_J} install; \
    # 替换默认html文件为自定义首页
    rm -rf /usr/local/openresty/nginx/html; \
    cp -r /tmp/custom-html /usr/local/openresty/nginx/html; \
    cd /tmp/build-files

# 编译 LuaRocks
RUN set -eu; \
    cd /tmp/build-files; \
    tar xzf luarocks-${RESTY_LUAROCKS_VERSION}.tar.gz; \
    cd luarocks-${RESTY_LUAROCKS_VERSION}; \
    ./configure \
        --prefix=/usr/local/openresty/luajit \
        --with-lua=/usr/local/openresty/luajit \
        --with-lua-include=/usr/local/openresty/luajit/include/luajit-2.1; \
    make build; \
    make install; \
    cd /tmp/build-files


# 复制 Nginx 配置模版文件
COPY nginx.conf /usr/local/openresty/nginx/conf/nginx.conf
# 复制 Nginx 默认站点配置文件
COPY nginx.vh.default.conf /usr/local/openresty/default.conf

# 复制 MyPanel WAF 模块
COPY waf /usr/local/openresty/lualib/waf

# 复制 entrypoint 脚本（支持动态配置WAF缓存大小）
COPY docker-entrypoint.sh /usr/local/openresty/docker-entrypoint.sh
RUN chmod +x /usr/local/openresty/docker-entrypoint.sh

# 清理构建文件
RUN rm -rf /tmp/build-files/*

# ============================================================
# Stage 2: 运行阶段 - 最小化 Alpine 3.23 运行时
# ============================================================
FROM ghcr.io/tekintian/alpine:3.23 AS runtime

# 软件源域名：与构建阶段共用同一个 build-arg，保证两个阶段源一致
ARG APK_MIRROR="dl-cdn.alpinelinux.org"

LABEL maintainer="MyPanel Team <tekintian@gmail.com>"
LABEL name="openresty"
LABEL version="1.27.1.2"

# OCI 标准化元信息
LABEL org.opencontainers.image.authors="MyPanel Team <tekintian@gmail.com>"
LABEL org.opencontainers.image.source="https://github.com/tekintian/mypanel"
LABEL org.opencontainers.image.url="https://ai.tekin.cn"
LABEL org.opencontainers.image.documentation="https://github.com/tekintian/mypanel/tree/master/appstore/apps/openresty"
LABEL org.opencontainers.image.title="OpenResty Runtime (Alpine)"
LABEL org.opencontainers.image.description="OpenResty 运行时镜像，基于 Alpine 3.23 构建，包含 WAF 模块"
LABEL org.opencontainers.image.licenses="BSD-2-Clause"
LABEL org.opencontainers.image.vendor="MyPanel"
LABEL org.opencontainers.image.base.name="ghcr.io/tekintian/alpine:3.23"
LABEL org.opencontainers.image.keywords="openresty,nginx,lua,waf,alpine,runtime"

# 环境变量
ENV PATH=/usr/local/openresty/luajit/bin:/usr/local/openresty/nginx/sbin:/usr/local/openresty/bin:$PATH \
    LUA_PATH="/usr/local/openresty/site/lualib/?.ljbc;/usr/local/openresty/site/lualib/?/init.ljbc;/usr/local/openresty/lualib/?.ljbc;/usr/local/openresty/lualib/?/init.ljbc;/usr/local/openresty/site/lualib/?.lua;/usr/local/openresty/site/lualib/?/init.lua;/usr/local/openresty/lualib/?.lua;/usr/local/openresty/lualib/?/init.lua;./?.lua;/usr/local/openresty/luajit/share/luajit-2.1/?.lua;/usr/local/share/lua/5.1/?.lua;/usr/local/share/lua/5.1/?/init.lua;/usr/local/openresty/luajit/share/lua/5.1/?.lua;/usr/local/openresty/luajit/share/lua/5.1/?/init.lua" \
    LUA_CPATH="/usr/local/openresty/site/lualib/?.so;/usr/local/openresty/lualib/?.so;./?.so;/usr/local/lib/lua/5.1/?.so;/usr/local/openresty/luajit/lib/lua/5.1/?.so;/usr/local/lib/lua/5.1/loadall.so;/usr/local/openresty/luajit/lib/lua/5.1/?.so"

# 从构建阶段复制 OpenResty
COPY --from=builder /usr/local/openresty /usr/local/openresty

# 安装运行时依赖 基础镜像里面已经集成了精简版的 tzdata 数据
RUN set -eu; \
    sed -i -E "s#(https?://)[^/]+#\1${APK_MIRROR}#g" /etc/apk/repositories; \
    echo "apk 源: ${APK_MIRROR}"; \
    apk update; \
    apk add --no-cache \
        gd \
        geoip \
        libxslt \
        perl \
        readline \
        zlib \
        openssl \
        pcre2 \
        ca-certificates \
        bash \
        curl \
        wget \
        libgcc \
        libstdc++ \
        brotli-libs; \
    adduser -S -D -H -h /var/www -s /sbin/nologin -G www-data www-data; \
    # 复制 libmaxminddb 运行时库
    if [ -d /usr/local/openresty/maxminddb/lib ]; then \
        cp -r /usr/local/openresty/maxminddb/lib/* /usr/lib/ 2>/dev/null || true; \
        ldconfig 2>/dev/null || true; \
    fi; \
    # 创建必要的目录
    mkdir -p /var/run/openresty /etc/nginx/conf.d; \
    mv /usr/local/openresty/default.conf /etc/nginx/conf.d/; \
    ln -s /etc/nginx/conf.d /usr/local/openresty/nginx/conf/conf.d; \
    # 清理
    rm -rf /var/cache/apk/* /tmp/*; \
    # 创建日志软链接到 stdout/stderr
    ln -sf /dev/stdout /usr/local/openresty/nginx/logs/access.log; \
    ln -sf /dev/stderr /usr/local/openresty/nginx/logs/error.log

WORKDIR /usr/local/openresty

# 暴露端口
EXPOSE 80 443

# 健康检查：使用容器内部探活端点(127.0.0.1:8686/healthz)，
# 不依赖任何站点/默认 server 是否存在
HEALTHCHECK --interval=60s --timeout=10s --start-period=60s --retries=3 \
    CMD curl -fsS http://127.0.0.1:8686/healthz || exit 1

# 使用 entrypoint 脚本启动（支持动态配置）
ENTRYPOINT ["/usr/local/openresty/docker-entrypoint.sh"]
CMD ["/usr/local/openresty/bin/openresty", "-g", "daemon off;"]

# 使用 SIGQUIT 信号优雅停止
STOPSIGNAL SIGQUIT
