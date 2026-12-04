#!/bin/bash
# ============================================================
# 预下载 OpenResty 1.27.1.2 构建依赖到 build/tmp/
#
# Dockerfile 会从构建上下文的 tmp/ 读取这些依赖；缺失时才在构建阶段联网下载，
# 而构建阶段网络中断会导致整次构建失败（且已缓存的编译进度全部作废）。
# 因此建议构建前先执行本脚本，把依赖固化到本地。
#
# 用法：
#   ./download_deps.sh                       # 海外：官方源 + GitHub（默认）
#   DEPS_SOURCE=gitee ./download_deps.sh     # 国内：ngx_brotli 走 Gitee 镜像
# ============================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TMP_DIR="${SCRIPT_DIR}/tmp"

RESTY_VERSION="${RESTY_VERSION:-1.27.1.2}"
RESTY_OPENSSL_VERSION="${RESTY_OPENSSL_VERSION:-3.4.1}"
RESTY_OPENSSL_PATCH_VERSION="${RESTY_OPENSSL_PATCH_VERSION:-3.4.1}"
RESTY_PCRE_VERSION="${RESTY_PCRE_VERSION:-10.47}"
RESTY_LUAROCKS_VERSION="${RESTY_LUAROCKS_VERSION:-3.12.2}"
RESTY_MAXMINDDB_VERSION="${RESTY_MAXMINDDB_VERSION:-1.13.3}"

# 依赖源：github(默认,海外最快) / gitee(国内镜像)
DEPS_SOURCE="${DEPS_SOURCE:-github}"

case "${DEPS_SOURCE}" in
    github) BROTLI_REPO="https://github.com/google/ngx_brotli.git" ;;
    gitee)  BROTLI_REPO="https://gitee.com/tekintian/ngx_brotli.git" ;;
    *) echo "❌ DEPS_SOURCE 只能是 github 或 gitee，当前: ${DEPS_SOURCE}"; exit 1 ;;
esac

RETRY=3
TIMEOUT=60

ok()   { echo "  ✅ $*"; }
warn() { echo "  ⚠️  $*"; }
fail() { echo "  ❌ $*"; }

mkdir -p "${TMP_DIR}"

# 完整性校验：只判「非空」会把下载中断的半截文件当成已完成，永久跳过，
# 最终在编译阶段报损坏。按文件类型做真实校验。
verify_file() {
    local filename="$1" path="${TMP_DIR}/$1"
    case "${filename}" in
        *.tar.gz|*.tgz) gzip -t "${path}" >/dev/null 2>&1 ;;
        *.zip)          unzip -tq "${path}" >/dev/null 2>&1 ;;
        *.patch)        head -n 1 "${path}" 2>/dev/null | grep -q '^diff --git' ;;
        *)              [ -s "${path}" ] ;;
    esac
}

# 下载单文件：已存在且校验通过则跳过；失败重试 RETRY 次
fetch() {
    local url="$1" filename="$2" path="${TMP_DIR}/$2"

    if [ -s "${path}" ]; then
        if verify_file "${filename}"; then
            ok "${filename} 已存在且校验通过，跳过"
            return 0
        fi
        warn "${filename} 已存在但校验失败（疑似下载中断的残文件），删除后重新下载"
        rm -f "${path}"
    fi

    local i
    for i in $(seq 1 "${RETRY}"); do
        echo "  ⬇️  下载 ${filename}（第 ${i}/${RETRY} 次）"
        if wget -q --timeout="${TIMEOUT}" --tries=1 -O "${path}" "${url}" \
           && [ -s "${path}" ] && verify_file "${filename}"; then
            ok "${filename} 下载完成并校验通过（$(du -h "${path}" | cut -f1)）"
            return 0
        fi
        rm -f "${path}"
        sleep 2
    done

    fail "${filename} 下载失败：${url}"
    return 1
}

echo "=========================================="
echo " 预下载 OpenResty ${RESTY_VERSION} 构建依赖"
echo " 依赖源: ${DEPS_SOURCE}"
echo " 缓存目录: ${TMP_DIR}"
echo "=========================================="
echo ""

echo "[1/7] OpenResty 源码"
fetch "https://openresty.org/download/openresty-${RESTY_VERSION}.tar.gz" \
      "openresty-${RESTY_VERSION}.tar.gz" || exit 1

echo "[2/7] OpenSSL 源码"
fetch "https://github.com/openssl/openssl/releases/download/openssl-${RESTY_OPENSSL_VERSION}/openssl-${RESTY_OPENSSL_VERSION}.tar.gz" \
      "openssl-${RESTY_OPENSSL_VERSION}.tar.gz" || exit 1

echo "[3/7] OpenSSL 补丁"
fetch "https://raw.githubusercontent.com/openresty/openresty/master/patches/openssl-${RESTY_OPENSSL_PATCH_VERSION}-sess_set_get_cb_yield.patch" \
      "openssl-${RESTY_OPENSSL_PATCH_VERSION}-sess_set_get_cb_yield.patch" || exit 1

echo "[4/7] PCRE2 源码"
fetch "https://github.com/PCRE2Project/pcre2/releases/download/pcre2-${RESTY_PCRE_VERSION}/pcre2-${RESTY_PCRE_VERSION}.tar.gz" \
      "pcre2-${RESTY_PCRE_VERSION}.tar.gz" || exit 1

echo "[5/7] LuaRocks 源码"
fetch "https://luarocks.org/releases/luarocks-${RESTY_LUAROCKS_VERSION}.tar.gz" \
      "luarocks-${RESTY_LUAROCKS_VERSION}.tar.gz" || exit 1

echo "[6/7] 第三方模块源码"
fetch "https://github.com/yaoweibin/ngx_http_substitutions_filter_module/archive/refs/heads/master.zip" \
      "ngx_http_substitutions_filter_module-master.zip" || exit 1
fetch "https://github.com/arut/nginx-rtmp-module/archive/refs/heads/master.zip" \
      "nginx-rtmp-module-master.zip" || exit 1
fetch "https://github.com/leev/ngx_http_geoip2_module/archive/refs/heads/master.zip" \
      "ngx_http_geoip2_module-master.zip" || exit 1
fetch "https://github.com/maxmind/libmaxminddb/releases/download/${RESTY_MAXMINDDB_VERSION}/libmaxminddb-${RESTY_MAXMINDDB_VERSION}.tar.gz" \
      "libmaxminddb-${RESTY_MAXMINDDB_VERSION}.tar.gz" || exit 1

echo "[7/7] ngx_brotli（含子模块）"
# 只判断目录存在会漏掉「克隆成功但子模块没拉下来」的半成品：
# ngx_brotli 的 config 与 deps/brotli 缺一不可，否则编译阶段必然失败。
if [ -f "${TMP_DIR}/ngx_brotli/config" ] && [ -d "${TMP_DIR}/ngx_brotli/deps/brotli" ]; then
    ok "ngx_brotli 已存在（含子模块），跳过"
else
    rm -rf "${TMP_DIR}/ngx_brotli"
    CLONE_OK=0
    for i in $(seq 1 "${RETRY}"); do
        echo "  ⬇️  克隆 ${BROTLI_REPO}（第 ${i}/${RETRY} 次）"
        if git clone --recursive --depth 1 "${BROTLI_REPO}" "${TMP_DIR}/ngx_brotli" \
           && [ -f "${TMP_DIR}/ngx_brotli/config" ] \
           && [ -d "${TMP_DIR}/ngx_brotli/deps/brotli" ]; then
            CLONE_OK=1
            break
        fi
        warn "第 ${i}/${RETRY} 次克隆不完整（仓库或子模块缺失），清理后重试"
        rm -rf "${TMP_DIR}/ngx_brotli"
        sleep 2
    done
    if [ "${CLONE_OK}" -ne 1 ]; then
        fail "ngx_brotli 克隆失败：${BROTLI_REPO}"
        exit 1
    fi
    ok "ngx_brotli 克隆完成（含 deps/brotli 子模块）"
fi

echo ""
echo "=========================================="
echo " 依赖清单"
echo "=========================================="
ls -1sh "${TMP_DIR}" | sed 's/^/  /'
echo ""
echo "✅ 依赖已就绪，可以执行 ./build.sh 构建镜像"
