#!/bin/bash

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
OUTPUT_DIR="${SCRIPT_DIR}/build_output"
mkdir -p "$OUTPUT_DIR"

GHCR_PROXY="${GHCR_PROXY:-mirror.ghproxy.com/}"
MIRROR="${CONTAINER_PACKAGE_URL:-mirrors.ustc.edu.cn}"
ALPINE_MIRROR="${ALPINE_MIRROR:-${MIRROR}}"
COMPOSER_MIRROR="${COMPOSER_MIRROR:-https://mirrors.aliyun.com/composer/}"
TZ_VALUE="${TZ:-Asia/Shanghai}"
PHP_EXTENSIONS="${PHP_EXTENSIONS:-}"

BUILT=0
FAILED=0
FAILED_LIST=""

echo "============================================"
echo " MyPanel PHP Alpine 一键构建验证脚本"
echo "============================================"
echo ""
echo -e "${CYAN}【国内加速配置】${NC}"
echo "  GHCR 代理:        ${GHCR_PROXY}ghcr.io"
echo "  Alpine 镜像:       ${ALPINE_MIRROR}"
echo "  Composer 镜像:     ${COMPOSER_MIRROR}"
echo ""
echo "其他参数:"
echo "  CONTAINER_PACKAGE_URL=$MIRROR"
echo "  TZ=$TZ_VALUE"
echo "  PHP_EXTENSIONS=$PHP_EXTENSIONS"
echo "  日志目录: $OUTPUT_DIR"
echo ""
echo -e "${YELLOW}如需修改加速源，可通过环境变量覆盖:${NC}"
echo "  GHCR_PROXY=gh-proxy.com/ bash test_build_php_alpine.sh"
echo "  ALPINE_MIRROR=mirrors.tuna.tsinghua.edu.cn bash test_build_php_alpine.sh"
echo "============================================"
echo ""

declare -a ALL_VERSIONS=(
  "5:5.6.40"
  "7:7.4.33" "7:7.3.33" "7:7.2.34" "7:7.1.33" "7:7.0.33"
  "8:8.6.0" "8:8.5.13" "8:8.4.28" "8:8.3.37" "8:8.2.36" "8:8.1.34" "8:8.0.30"
)

TARGET_VERSION="${1:-}"

filter_versions() {
  local v
  for v in "${ALL_VERSIONS[@]}"; do
    local branch="${v%%:*}"
    local ver="${v##*:}"
    if [ -z "$TARGET_VERSION" ]; then
      echo "$v"
    elif [[ "$ver" == *"$TARGET_VERSION"* ]]; then
      echo "$v"
    elif [ "$branch" == "$TARGET_VERSION" ]; then
      echo "$v"
    fi
  done
}

VERSIONS=($(filter_versions))

if [ ${#VERSIONS[@]} -eq 0 ]; then
  echo -e "${RED}没有匹配的版本: $TARGET_VERSION${NC}"
  exit 1
fi

echo "待构建 ${#VERSIONS[@]} 个版本:"
for v in "${VERSIONS[@]}"; do
  echo "  php/${v%%:*} -> ${v##*:}"
done
echo ""

PROXY_GHCR="${GHCR_PROXY}ghcr.io"

pull_with_proxy() {
  local ver="$1"
  local proxied="${PROXY_GHCR}/tekintian/php:${ver}-fpm-alpine"
  local original="ghcr.io/tekintian/php:${ver}-fpm-alpine"

  echo -n "    拉取基础镜像 $original ... "
  if docker pull "$original" >/dev/null 2>&1; then
    echo -e "${GREEN}OK (直连)${NC}"
    docker tag "$original" "$proxied" >/dev/null 2>&1
    return 0
  fi

  echo "直连失败，尝试代理..."
  if docker pull "$proxied" >/dev/null 2>&1; then
    echo -e "${GREEN}OK (${GHCR_PROXY}代理)${NC}"
    docker tag "$proxied" "$original" >/dev/null 2>&1
    return 0
  fi

  echo -e "${RED}失败 (直连和代理都不可用)${NC}"
  return 1
}

build_one() {
  local branch="$1"
  local ver="$2"
  local dir="${SCRIPT_DIR}/apps/php/${branch}"
  local image="mypanel-php:${ver}-test"
  local log="${OUTPUT_DIR}/php${branch}-${ver}.log"
  local cname="php-fpm-test-${ver//./-}"

  echo ""
  echo -e "${YELLOW}>>> [$((BUILT + FAILED + 1))/$((BUILT + FAILED))] php/${branch} PHP ${ver}${NC}"

  if [ ! -d "$dir" ]; then
    echo -e "    ${RED}目录不存在: $dir${NC}"
    FAILED=$((FAILED + 1))
    FAILED_LIST="${FAILED_LIST}\n  php/${branch} ${ver}: 目录不存在"
    return 1
  fi

  pull_with_proxy "$ver" || {
    FAILED=$((FAILED + 1))
    FAILED_LIST="${FAILED_LIST}\n  php/${branch} ${ver}: 基础镜像不存在"
    return 1
  }

  echo -n "    docker build ... "
  cd "$dir"

  docker build \
    -f build/Dockerfile \
    --build-arg "PHP_IMAGE=${PROXY_GHCR}/tekintian/php:${ver}-fpm-alpine" \
    --build-arg "CONTAINER_PACKAGE_URL=${MIRROR}" \
    --build-arg "PHP_EXTENSIONS=${PHP_EXTENSIONS}" \
    --build-arg "TZ=${TZ_VALUE}" \
    -t "$image" \
    --progress=plain \
    ./build > "$log" 2>&1
  local rc=$?

  if [ $rc -ne 0 ]; then
    echo -e "${RED}失败 (exit=$rc)${NC}"
    echo "    日志尾部:"
    tail -30 "$log" | sed 's/^/      /'
    FAILED=$((FAILED + 1))
    FAILED_LIST="${FAILED_LIST}\n  php/${branch} ${ver}: build 失败"
    return 1
  fi

  echo -e "${GREEN}OK${NC}"
  BUILT=$((BUILT + 1))

  echo -n "    php CLI 验证 ... "
  if docker run --rm "$image" php -v >/dev/null 2>&1; then
    echo -e "${GREEN}OK${NC}"
  else
    echo -e "${RED}失败${NC}"
    FAILED=$((FAILED + 1))
    FAILED_LIST="${FAILED_LIST}\n  php/${branch} ${ver}: php CLI 验证失败"
    return 1
  fi

  echo -n "    php-fpm 前台运行验证 ... "
  docker rm -f "$cname" >/dev/null 2>&1
  docker run -d --name "$cname" "$image" >/dev/null 2>&1
  sleep 3
  local fpm_log
  fpm_log=$(docker logs "$cname" 2>&1)
  local still_running
  still_running=$(docker inspect "$cname" --format '{{.State.Running}}' 2>/dev/null)

  if echo "$fpm_log" | grep -q "ready to handle connections" && [ "$still_running" = "true" ]; then
    echo -e "${GREEN}OK (daemonize=no, pid 1 前台运行)${NC}"
  elif echo "$fpm_log" | grep -q "fpm is running"; then
    echo -e "${YELLOW}部分OK (有 fpm 日志但运行状态不确定)${NC}"
  else
    echo -e "${RED}失败${NC}"
    echo "    php-fpm 日志:"
    echo "$fpm_log" | sed 's/^/      /' | head -10
    FAILED=$((FAILED + 1))
    FAILED_LIST="${FAILED_LIST}\n  php/${branch} ${ver}: php-fpm 前台运行失败"
    docker rm -f "$cname" >/dev/null 2>&1
    return 1
  fi
  docker rm -f "$cname" >/dev/null 2>&1

  local img_size
  img_size=$(docker images "$image" --format '{{.Size}}')
  echo "    镜像大小: $img_size"

  docker rmi "$image" >/dev/null 2>&1

  return 0
}

echo ""
echo "============================================"
echo "  开始构建 ${#VERSIONS[@]} 个版本..."
echo "============================================"

for entry in "${VERSIONS[@]}"; do
  branch="${entry%%:*}"
  ver="${entry##*:}"
  build_one "$branch" "$ver" || true
done

echo ""
echo "============================================"
echo -e "  构建完成: ${GREEN}成功 $BUILT${NC} / ${RED}失败 $FAILED${NC}"
echo "  日志目录: $OUTPUT_DIR"
echo "============================================"

if [ -n "$FAILED_LIST" ]; then
  echo ""
  echo -e "${RED}失败列表:${NC}"
  echo -e "$FAILED_LIST"
  echo ""
  echo "查看失败日志:"
  for entry in "${VERSIONS[@]}"; do
    branch="${entry%%:*}"
    ver="${entry##*:}"
    if ! grep -q "php/${branch} ${ver}" <<< "$FAILED_LIST"; then
      continue
    fi
    echo "  tail -50 ${OUTPUT_DIR}/php${branch}-${ver}.log"
  done
  exit 1
fi
