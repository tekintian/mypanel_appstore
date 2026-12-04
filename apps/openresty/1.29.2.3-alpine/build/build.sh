#!/usr/bin/env bash
# ============================================================
# OpenResty 镜像构建脚本（面向海外服务器）
#
# 流程：环境预检 -> 预下载依赖 -> 构建镜像 -> 容器自检 -> 打多标签 -> 可选推送
#
# 常用示例：
#   ./build.sh                                   # 官方源构建，产出精确构建标签
#   ./build.sh --date-tag --sha-tag              # 额外打「日期」「提交短哈希」独立标签
#   ./build.sh --push                            # 构建并推送精确标签 + 普通标签到 3 仓库
#   ./build.sh --push --latest                   # 额外覆盖推送 latest（默认不推）
#   ./build.sh --skip-deps                       # 依赖已在 tmp/ 就绪，跳过下载
#   ./build.sh --apk-mirror mirrors.aliyun.com \
#              --brotli-repo https://gitee.com/tekintian/ngx_brotli.git   # 国内源
#
# 说明：本脚本只构建镜像，不参与面板安装；面板安装始终拉取 registry 镜像。
# ============================================================

set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

# ---------- 默认配置（可用同名环境变量覆盖）----------
IMAGE_REPO="${IMAGE_REPO:-tekintian/openresty}"
IMAGE_TAG="${IMAGE_TAG:-1.29.2.3-alpine}"
APK_MIRROR="${APK_MIRROR:-dl-cdn.alpinelinux.org}"
NGX_BROTLI_REPO="${NGX_BROTLI_REPO:-https://github.com/google/ngx_brotli.git}"
DEPS_SOURCE="${DEPS_SOURCE:-github}"
MIN_DISK_GB="${MIN_DISK_GB:-15}"

# 源码版本：download_deps.sh 预下载与 Dockerfile 编译共用同一组取值，
# 只在这里定义一次，避免两处默认值漂移导致「下载的版本 ≠ 编译的版本」。
RESTY_VERSION="${RESTY_VERSION:-1.29.2.3}"
RESTY_OPENSSL_VERSION="${RESTY_OPENSSL_VERSION:-3.5.5}"
# OpenSSL 补丁版本：官方 patches 目录按此版本号命名，可与 OpenSSL 版本不同
RESTY_OPENSSL_PATCH_VERSION="${RESTY_OPENSSL_PATCH_VERSION:-3.5.5}"
RESTY_PCRE_VERSION="${RESTY_PCRE_VERSION:-10.47}"
RESTY_LUAROCKS_VERSION="${RESTY_LUAROCKS_VERSION:-3.12.2}"
RESTY_MAXMINDDB_VERSION="${RESTY_MAXMINDDB_VERSION:-1.13.3}"

RESTY_J="${RESTY_J:-}"
NO_CACHE=0
SKIP_DEPS=0
SKIP_VERIFY=0
DATE_TAG=0
SHA_TAG=0
DO_PUSH=0
PUSH_LATEST=0
PUSH_FLOAT=1
VERBOSE=0

FULL_IMAGE="${IMAGE_REPO}:${IMAGE_TAG}"

# ---------- 输出 ----------
if [ -t 1 ]; then
    C_RESET='\033[0m'; C_INFO='\033[1;34m'; C_OK='\033[1;32m'; C_WARN='\033[1;33m'; C_ERR='\033[1;31m'
else
    C_RESET=''; C_INFO=''; C_OK=''; C_WARN=''; C_ERR=''
fi

step()  { echo -e "\n${C_INFO}==== $* ====${C_RESET}"; }
ok()    { echo -e "  ${C_OK}✅ $*${C_RESET}"; }
warn()  { echo -e "  ${C_WARN}⚠️  $*${C_RESET}"; }
err()   { echo -e "  ${C_ERR}❌ $*${C_RESET}" >&2; }
die()   { err "$*"; exit 1; }

usage() {
    sed -n '2,16p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
    cat <<'USAGE'

参数：
  -t, --tag <tag>        镜像主标签（默认 1.29.2.3-alpine）
  -j, --jobs <n>         编译并行度（默认 min(CPU 核数, 8)）
      --apk-mirror <host>      apk 软件源域名（默认 dl-cdn.alpinelinux.org）
      --brotli-repo <url>      ngx_brotli 仓库地址（默认 GitHub 官方仓库）
      --deps-source <src>      依赖源 github|gitee（默认 github）
      --no-cache               禁用 Docker 构建缓存
      --skip-deps              跳过依赖预下载
      --skip-verify            跳过容器自检
      --date-tag               额外打 YYYYMMDD 标签
      --sha-tag                额外打 git 提交短哈希标签
                               （精确标签 <tag>-YYYYMMDD-<sha> 始终产出）
      --push                   构建通过后调用 push.sh 推送镜像
      --no-float               --push 时不推普通标签（1.29.2.3-alpine / 1.29），只推精确标签
      --latest                 --push 时额外覆盖推送 latest 标签（默认不推，避免误改全局最新）
  -v, --verbose          使用 plain 构建日志
  -h, --help             显示帮助

环境变量：IMAGE_REPO IMAGE_TAG APK_MIRROR NGX_BROTLI_REPO DEPS_SOURCE RESTY_J MIN_DISK_GB
          RESTY_VERSION RESTY_OPENSSL_VERSION RESTY_OPENSSL_PATCH_VERSION RESTY_PCRE_VERSION RESTY_LUAROCKS_VERSION RESTY_MAXMINDDB_VERSION
USAGE
}

while [ $# -gt 0 ]; do
    case "$1" in
        -t|--tag)          IMAGE_TAG="$2"; FULL_IMAGE="${IMAGE_REPO}:${IMAGE_TAG}"; shift 2 ;;
        -j|--jobs)         RESTY_J="$2"; shift 2 ;;
        --apk-mirror)      APK_MIRROR="$2"; shift 2 ;;
        --brotli-repo)     NGX_BROTLI_REPO="$2"; shift 2 ;;
        --deps-source)     DEPS_SOURCE="$2"; shift 2 ;;
        --no-cache)        NO_CACHE=1; shift ;;
        --skip-deps)       SKIP_DEPS=1; shift ;;
        --skip-verify)     SKIP_VERIFY=1; shift ;;
        --date-tag)        DATE_TAG=1; shift ;;
        --sha-tag)         SHA_TAG=1; shift ;;
        --push)            DO_PUSH=1; shift ;;
        --no-float)        PUSH_FLOAT=0; shift ;;
        --latest)          PUSH_LATEST=1; shift ;;
        -v|--verbose)      VERBOSE=1; shift ;;
        -h|--help)         usage; exit 0 ;;
        *)                 die "未知参数: $1（--help 查看用法）" ;;
    esac
done

# ---------- 1. 环境预检 ----------
step "1/6 环境预检"

command -v docker >/dev/null 2>&1 || die "未安装 docker"
docker info >/dev/null 2>&1 || die "Docker 守护进程不可用（确认使用 root 或当前用户在 docker 组内）"
ok "docker $(docker version --format '{{.Server.Version}}' 2>/dev/null || echo ok)"

if [ -z "${RESTY_J}" ]; then
    RESTY_J="$(nproc 2>/dev/null || getconf _NPROCESSORS_ONLN 2>/dev/null || echo 4)"
    [ "${RESTY_J}" -gt 8 ] && RESTY_J=8
fi
ok "编译并行度 RESTY_J=${RESTY_J}"

AVAIL_GB="$(df -Pk "${SCRIPT_DIR}" | awk 'NR==2{print int($4/1024/1024)}')"
if [ "${AVAIL_GB}" -lt "${MIN_DISK_GB}" ]; then
    die "磁盘可用空间 ${AVAIL_GB}GB，低于要求的 ${MIN_DISK_GB}GB（编译 + 中间层较占空间）"
fi
ok "磁盘可用 ${AVAIL_GB}GB"

# 运行期挂载的 conf/nginx.conf 必须与镜像内 build/nginx.conf 完全一致，
# 否则「镜像里烘焙的配置」与「面板挂载的配置」会分叉。
if ! cmp -s "${APP_DIR}/conf/nginx.conf" "${SCRIPT_DIR}/nginx.conf"; then
    die "conf/nginx.conf 与 build/nginx.conf 不一致，请先同步这两份配置再构建"
fi
ok "conf/nginx.conf 与 build/nginx.conf 一致"

for bin in git wget unzip; do
    command -v "${bin}" >/dev/null 2>&1 || die "缺少命令: ${bin}（依赖预下载需要）"
done
ok "依赖下载工具就绪 (git/wget/unzip)"

echo "  镜像: ${FULL_IMAGE}"
echo "  apk 源: ${APK_MIRROR}"
echo "  brotli 仓库: ${NGX_BROTLI_REPO}"

# ---------- 2. 依赖预下载 ----------
step "2/6 依赖预下载"

# tmp/ 是构建依赖缓存目录，Dockerfile 会 COPY 它；即使跳过下载也保证目录存在，
# 避免「源目录不存在」导致 docker build 直接失败。
mkdir -p "${SCRIPT_DIR}/tmp"

if [ "${SKIP_DEPS}" -eq 1 ]; then
    warn "已跳过依赖预下载（构建阶段缺文件会现场联网下载）"
else
    RESTY_VERSION="${RESTY_VERSION}" \
    RESTY_OPENSSL_VERSION="${RESTY_OPENSSL_VERSION}" \
    RESTY_OPENSSL_PATCH_VERSION="${RESTY_OPENSSL_PATCH_VERSION}" \
    RESTY_PCRE_VERSION="${RESTY_PCRE_VERSION}" \
    RESTY_LUAROCKS_VERSION="${RESTY_LUAROCKS_VERSION}" \
    RESTY_MAXMINDDB_VERSION="${RESTY_MAXMINDDB_VERSION}" \
    DEPS_SOURCE="${DEPS_SOURCE}" \
        bash "${SCRIPT_DIR}/download_deps.sh" || die "依赖预下载失败"
fi

# ---------- 3. 构建镜像 ----------
step "3/6 构建镜像"

export DOCKER_BUILDKIT=1

BUILD_ARGS=(
    -f "${SCRIPT_DIR}/Dockerfile"
    -t "${FULL_IMAGE}"
    --build-arg "APK_MIRROR=${APK_MIRROR}"
    --build-arg "NGX_BROTLI_REPO=${NGX_BROTLI_REPO}"
    --build-arg "RESTY_VERSION=${RESTY_VERSION}"
    --build-arg "RESTY_OPENSSL_VERSION=${RESTY_OPENSSL_VERSION}"
    --build-arg "RESTY_OPENSSL_PATCH_VERSION=${RESTY_OPENSSL_PATCH_VERSION}"
    --build-arg "RESTY_PCRE_VERSION=${RESTY_PCRE_VERSION}"
    --build-arg "RESTY_LUAROCKS_VERSION=${RESTY_LUAROCKS_VERSION}"
    --build-arg "RESTY_MAXMINDDB_VERSION=${RESTY_MAXMINDDB_VERSION}"
    --build-arg "RESTY_J=${RESTY_J}"
)
[ "${NO_CACHE}" -eq 1 ] && BUILD_ARGS+=(--no-cache)
[ "${VERBOSE}" -eq 1 ] && BUILD_ARGS+=(--progress=plain)

GIT_SHA="$(git -C "${APP_DIR}" rev-parse --short HEAD 2>/dev/null || echo unknown)"
BUILD_DATE="$(date -u +%Y%m%d)"
# 构建识别：日期 + 提交短哈希。无状态、可排序、可溯源，重复构建天然幂等
BUILD_ID="${IMAGE_TAG}-${BUILD_DATE}-${GIT_SHA}"
BUILD_ARGS+=(--label "org.opencontainers.image.version=${BUILD_ID}")
BUILD_ARGS+=(--label "org.opencontainers.image.revision=${GIT_SHA}")
BUILD_ARGS+=(--label "org.opencontainers.image.created=$(date -u +%Y-%m-%dT%H:%M:%SZ)")

echo "  docker build ${BUILD_ARGS[*]} ${SCRIPT_DIR}"
START_TS=$(date +%s)
docker build "${BUILD_ARGS[@]}" "${SCRIPT_DIR}" || die "镜像构建失败（上方为构建日志）"
COST=$(( $(date +%s) - START_TS ))
ok "构建完成，耗时 $((COST/60))m$((COST%60))s"

IMAGE_SIZE="$(docker image inspect "${FULL_IMAGE}" --format '{{.Size}}' 2>/dev/null || echo 0)"
ok "镜像大小: $(( IMAGE_SIZE / 1024 / 1024 ))MB (${FULL_IMAGE})"

# ---------- 4. 容器自检 ----------
step "4/6 容器自检"

VERIFY_FAILED=0
check() {
    local desc="$1"; shift
    if "$@" >/dev/null 2>&1; then
        ok "${desc}"
    else
        err "${desc}"
        VERIFY_FAILED=$((VERIFY_FAILED + 1))
    fi
}

if [ "${SKIP_VERIFY}" -eq 1 ]; then
    warn "已跳过容器自检"
else
    CNAME="openresty-buildcheck-$$"
    docker rm -f "${CNAME}" >/dev/null 2>&1 || true

    cleanup() { docker rm -f "${CNAME}" >/dev/null 2>&1 || true; }
    trap cleanup EXIT

    # 不发布任何宿主机端口，避免与服务器上已有站点冲突
    docker run -d --name "${CNAME}" "${FULL_IMAGE}" >/dev/null || die "容器启动失败"

    echo "  等待服务就绪..."
    READY=0
    for _ in $(seq 1 60); do
        if docker exec "${CNAME}" curl -fsS -m 2 http://127.0.0.1:8686/healthz >/dev/null 2>&1; then
            READY=1; break
        fi
        if [ "$(docker inspect -f '{{.State.Running}}' "${CNAME}" 2>/dev/null)" != "true" ]; then
            break
        fi
        sleep 1
    done

    if [ "${READY}" -ne 1 ]; then
        err "容器未在 60s 内就绪，输出容器日志："
        docker logs --tail 60 "${CNAME}" 2>&1 | sed 's/^/    /' || true
        VERIFY_FAILED=$((VERIFY_FAILED + 1))
    else
        ok "内部探活 127.0.0.1:8686/healthz 返回 ok"
    fi

    if [ "${READY}" -eq 1 ]; then
        NGX_VER="$(docker exec "${CNAME}" openresty -V 2>&1 || true)"

        check "nginx 配置语法 (openresty -t)" \
              docker exec "${CNAME}" openresty -t
        check "WAF 核心模块已内置 (lualib/waf/core.lua)" \
              docker exec "${CNAME}" sh -c 'test -f /usr/local/openresty/lualib/waf/core.lua'
        check "WAF 全部 Lua 文件语法正确" \
              docker exec "${CNAME}" sh -c 'find /usr/local/openresty/lualib/waf -name "*.lua" -exec luajit -bl {} \; >/dev/null'
        check "WAF 管理接口可用 (127.0.0.1:8081/waf/health)" \
              docker exec "${CNAME}" curl -fsS -m 3 http://127.0.0.1:8081/waf/health

        for mod in --with-stream --with-stream_ssl_preread_module --with-stream_realip_module \
                   --with-http_v3_module ngx_brotli ngx_http_substitutions_filter_module \
                   nginx-rtmp-module ngx_http_geoip2_module; do
            if printf '%s' "${NGX_VER}" | grep -q -- "${mod}"; then
                ok "编译模块包含 ${mod}"
            else
                err "编译模块缺失 ${mod}"
                VERIFY_FAILED=$((VERIFY_FAILED + 1))
            fi
        done

        check "运行期依赖完整 (bash/curl/openssl)" \
              docker exec "${CNAME}" sh -c 'command -v bash >/dev/null && command -v curl >/dev/null && command -v openssl >/dev/null'
    fi

    cleanup
    trap - EXIT

    if [ "${VERIFY_FAILED}" -ne 0 ]; then
        die "自检失败 ${VERIFY_FAILED} 项，镜像不可用"
    fi
fi

# ---------- 5. 打标签 ----------
step "5/6 打标签"

# 精确构建标签始终产出：同名 tag 会被覆盖，但精确 tag 不会
PRECISE_IMAGE="${IMAGE_REPO}:${BUILD_ID}"
EXTRA_TAGS=("${PRECISE_IMAGE}")
if [ "${DATE_TAG}" -eq 1 ]; then
    EXTRA_TAGS+=("${IMAGE_REPO}:${IMAGE_TAG}-${BUILD_DATE}")
fi
if [ "${SHA_TAG}" -eq 1 ]; then
    EXTRA_TAGS+=("${IMAGE_REPO}:${IMAGE_TAG}-${GIT_SHA}")
fi

for t in "${EXTRA_TAGS[@]}"; do
    docker tag "${FULL_IMAGE}" "${t}"
    ok "本地别名 ${t}"
done
echo ""
echo "  说明：以上是本地别名（无 registry 前缀即 docker.io 格式）。"
echo "  推送时由 push.sh 派生为 Docker Hub / GHCR / 阿里云 ACR 三仓库引用。"
echo "  默认推精确标签（带日期 + sha）+ 普通标签（1.29.2.3-alpine / 1.29）；latest 需 --latest。"

# ---------- 6. 推送 ----------
step "6/6 推送"

if [ "${DO_PUSH}" -eq 1 ]; then
    PUSH_OPTS=()
    [ "${PUSH_FLOAT}" -eq 1 ] || PUSH_OPTS+=(--no-float)
    [ "${PUSH_LATEST}" -eq 1 ] && PUSH_OPTS+=(--latest)
    bash "${SCRIPT_DIR}/push.sh" "${PUSH_OPTS[@]}" "${FULL_IMAGE}" "${EXTRA_TAGS[@]}" || die "推送失败"
else
    warn "未推送（如需推送请加 --push）"
    if [ "${PUSH_LATEST}" -eq 1 ]; then
        warn "--latest 仅在 --push 时生效，本次未推送"
    fi
fi

echo ""
echo -e "${C_OK}==========================================${C_RESET}"
echo -e "${C_OK} 构建完成${C_RESET}"
echo -e "${C_OK}==========================================${C_RESET}"
echo "  浮动标签: ${FULL_IMAGE}"
echo "  精确标签: ${PRECISE_IMAGE}"
for t in "${EXTRA_TAGS[@]}"; do
    [ "$t" = "${PRECISE_IMAGE}" ] || echo "  附加标签: ${t}"
done
echo "  构建识别: ${BUILD_ID}"
echo "  提交: ${GIT_SHA}"
echo ""
echo "  面板安装侧无需改动：面板始终拉取 registry 镜像，"
echo "  请确保 ${FULL_IMAGE} 已推送到面板配置的镜像仓库。"
echo ""
echo "  已装机器升级：把 compose 的 image 改为 ${PRECISE_IMAGE}，"
echo "  再 docker compose up -d —— 本地缺该 tag 才会触发 pull 与容器重建。"
echo ""
