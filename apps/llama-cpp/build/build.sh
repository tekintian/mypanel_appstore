#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DOCKERFILE="${1:-Dockerfile.alpine}"
case "${DOCKERFILE}" in
  /*) ;;
  *) DOCKERFILE="${SCRIPT_DIR}/${DOCKERFILE}" ;;
esac

IMAGE="${IMAGE:-tekintian/llama-cpp}"
LLAMA_REPO="${LLAMA_REPO:-https://github.com/tekintian/llama.cpp.git}"
LLAMA_REF="${LLAMA_REF:-master}"
# 指定 LLAMA_SRC 则用本地源码；留空则直接从远程仓库浅克隆
LLAMA_SRC="${LLAMA_SRC:-}"
BUILD_DATE="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

# 推送目标：默认 dockerhub ghcr aliyun 全推，可用 PUSH_TARGETS 裁剪（留空则只构建）
PUSH_TARGETS="${PUSH_TARGETS-dockerhub ghcr aliyun}"
ALIYUN_REGISTRY="${ALIYUN_REGISTRY:-registry.cn-hangzhou.aliyuncs.com}"
ALIYUN_NAMESPACE="${ALIYUN_NAMESPACE:-tekintian}"
ALIYUN_REPO="${ALIYUN_REPO:-ai}"

if [ -n "${LLAMA_SRC}" ] && [ ! -d "${LLAMA_SRC}" ]; then
  echo "LLAMA_SRC 已指定但不是目录: ${LLAMA_SRC}" >&2
  exit 1
fi
if [ ! -f "${DOCKERFILE}" ]; then
  echo "Dockerfile 不存在: ${DOCKERFILE}" >&2
  exit 1
fi
if [ ! -f "${SCRIPT_DIR}/start.sh" ]; then
  echo "start.sh 不存在: ${SCRIPT_DIR}/start.sh" >&2
  exit 1
fi

if [ -n "${LLAMA_SRC}" ]; then
  SRC_MODE="local"
  SRC_DESC="本地源码 ${LLAMA_SRC}"
else
  SRC_MODE="remote"
  SRC_DESC="远程仓库 ${LLAMA_REPO} @ ${LLAMA_REF}"
  if ! command -v git >/dev/null 2>&1; then
    echo "远程模式需要宿主机安装 git（或改用 LLAMA_SRC 指定本地源码）" >&2
    exit 1
  fi
fi

# 远程 ref 解析：拿不到就回退到 LLAMA_REF 本身
remote_rev() {
  local sha
  sha="$(git ls-remote "${LLAMA_REPO}" "${LLAMA_REF}" 2>/dev/null | awk 'NR==1{print $1}')" || true
  if [ -z "${sha}" ]; then
    sha="$(git ls-remote "${LLAMA_REPO}" HEAD 2>/dev/null | awk 'NR==1{print $1}')" || true
  fi
  [ -n "${sha}" ] || return 1
  echo "${sha:0:10}"
}

# 版本：优先 LLAMA_VERSION；本地仓库用 git describe；远程用 ls-remote 短 hash；最后用 ref
if [ -z "${LLAMA_VERSION:-}" ]; then
  if [ "${SRC_MODE}" = "local" ]; then
    if git -C "${LLAMA_SRC}" rev-parse --git-dir >/dev/null 2>&1; then
      LLAMA_VERSION="$(git -C "${LLAMA_SRC}" describe --tags --always --dirty 2>/dev/null || echo "${LLAMA_REF}")"
    else
      LLAMA_VERSION="${LLAMA_REF}"
    fi
  else
    LLAMA_VERSION="$(remote_rev || echo "${LLAMA_REF}")"
  fi
fi

# 变体取自 Dockerfile 文件名：Dockerfile.alpine → 服务端/alpine，
# Dockerfile.debian → 服务端/debian，Dockerfile.full → 全功能/debian
VARIANT="$(basename "${DOCKERFILE}")"
case "${VARIANT}" in
  Dockerfile.*) VARIANT="${VARIANT#Dockerfile.}" ;;
  *)            VARIANT="custom" ;;
esac
case "${VARIANT}" in
  alpine|debian) FLAVOR="server"; DISTRO="${VARIANT}" ;;
  full)          FLAVOR="full";   DISTRO="debian" ;;
  full-*)        FLAVOR="full";   DISTRO="${VARIANT#full-}" ;;
  server-*)      FLAVOR="server"; DISTRO="${VARIANT#server-}" ;;
  *)             FLAVOR="${VARIANT}"; DISTRO="alpine" ;;
esac
TAG_VERSION="${LLAMA_VERSION}-${FLAVOR}-${DISTRO}"
# 浮动 tag：默认 server/alpine 沿用 server，全功能用 full，其余用 <flavor>-<distro>
if [ "${FLAVOR}-${DISTRO}" = "server-alpine" ]; then
  TAG_FLOAT="server"
elif [ "${FLAVOR}-${DISTRO}" = "full-debian" ]; then
  TAG_FLOAT="full"
else
  TAG_FLOAT="${FLAVOR}-${DISTRO}"
fi
# 变体别名 tag，如 server-alpine / full-debian；与上面两个重复时不重复构建
TAG_ALIAS="${FLAVOR}-${DISTRO}"
TAGS=("${TAG_VERSION}" "${TAG_FLOAT}")
if [ "${TAG_ALIAS}" != "${TAG_VERSION}" ] && [ "${TAG_ALIAS}" != "${TAG_FLOAT}" ]; then
  TAGS+=("${TAG_ALIAS}")
fi

# 组装临时构建上下文。
# Docker Engine 20.10.x 的 docker build 不支持 --build-context（具名上下文），
# 所以这里把源码放进临时目录，再补上 Dockerfile 与 start.sh，
# 用普通构建上下文 + COPY . . 的方式构建，新旧引擎都能跑。
CTX_DIR="$(mktemp -d "${TMPDIR:-/tmp}/llama-ctx.XXXXXX")"
cleanup() { rm -rf "${CTX_DIR}"; }
trap cleanup EXIT

clone_remote() {
  local dest="$1"
  rm -rf "${dest}"
  if git clone --depth 1 --branch "${LLAMA_REF}" --quiet "${LLAMA_REPO}" "${dest}"; then
    return 0
  fi
  # ref 是提交号等非分支/标签时，--branch 会失败，退化为 clone + fetch FETCH_HEAD
  echo "ref ${LLAMA_REF} 无法直接浅克隆，改用 clone + fetch 方式" >&2
  rm -rf "${dest}"
  git clone --depth 1 --quiet "${LLAMA_REPO}" "${dest}"
  git -C "${dest}" fetch --depth 1 --quiet origin "${LLAMA_REF}"
  git -C "${dest}" checkout --quiet --detach FETCH_HEAD
}

echo "源码来源: ${SRC_DESC}"
if [ "${SRC_MODE}" = "local" ]; then
  if cp -al "${LLAMA_SRC}/." "${CTX_DIR}/" 2>/dev/null; then
    echo "构建上下文: ${CTX_DIR}（源码硬链接）"
  else
    echo "构建上下文: ${CTX_DIR}（源码复制，跨文件系统无法硬链接）"
    cp -a "${LLAMA_SRC}/." "${CTX_DIR}/"
  fi
else
  echo "正在浅克隆到构建上下文: ${CTX_DIR}"
  clone_remote "${CTX_DIR}"
fi
cp "${SCRIPT_DIR}/start.sh" "${CTX_DIR}/start.sh"
cp "${DOCKERFILE}" "${CTX_DIR}/Dockerfile.build"

# 新引擎默认附加 provenance/SBOM 证明清单，阿里云仓库不支持
# （推送会报 unknown manifest class for application/vnd.oci.empty.v1+json）；
# 旧引擎（如 20.10.12）没有该参数且本身不产生 attestation，需按支持情况跳过。
BUILD_FLAGS=()
if docker build --help 2>/dev/null | grep -q -- '--provenance'; then
  BUILD_FLAGS+=(--provenance=false)
fi
if docker build --help 2>/dev/null | grep -q -- '--sbom'; then
  BUILD_FLAGS+=(--sbom=false)
fi

TAG_ARGS=()
for tag in "${TAGS[@]}"; do
  TAG_ARGS+=(-t "${IMAGE}:${tag}")
done

docker build ${BUILD_FLAGS[@]+"${BUILD_FLAGS[@]}"} \
  -f "${CTX_DIR}/Dockerfile.build" \
  ${TAG_ARGS[@]+"${TAG_ARGS[@]}"} \
  --build-arg BUILD_DATE="${BUILD_DATE}" \
  --build-arg LLAMA_VERSION="${LLAMA_VERSION}" \
  --build-arg LLAMA_REPO="${LLAMA_REPO}" \
  --build-arg LLAMA_REF="${LLAMA_REF}" \
  "${CTX_DIR}"

if [ -z "${PUSH_TARGETS}" ]; then
  echo ""
  echo "构建完成（未配置推送目标）:"
  for tag in "${TAGS[@]}"; do
    echo "  ${IMAGE}:${tag}"
  done
  exit 0
fi

# 阿里云同一命名空间下放多个应用，tag 需带 llama-cpp- 前缀
aliyun_tag() {
  case "$1" in
    server) echo "llama-cpp-server-alpine" ;;
    full)   echo "llama-cpp-full" ;;
    *)      echo "llama-cpp-$1" ;;
  esac
}

PUSH_FAILED=()
PUSHED=()
push_tag() {
  local tag="$1" src="${IMAGE}:${1}" dst target seen
  for target in ${PUSH_TARGETS}; do
    case "${target}" in
      dockerhub) dst="${IMAGE}:${tag}" ;;
      ghcr)      dst="ghcr.io/${IMAGE}:${tag}" ;;
      aliyun)    dst="${ALIYUN_REGISTRY}/${ALIYUN_NAMESPACE}/${ALIYUN_REPO}:$(aliyun_tag "${tag}")" ;;
      *)
        echo "未知推送目标: ${target}" >&2
        PUSH_FAILED+=("${target}")
        continue
        ;;
    esac
    # server 与 server-alpine 在阿里云映射到同一 tag，已推过的不重复推送
    for seen in ${PUSHED[@]+"${PUSHED[@]}"}; do
      if [ "${seen}" = "${dst}" ]; then
        continue 2
      fi
    done
    PUSHED+=("${dst}")
    echo "==> [${target}] ${dst}"
    if ! docker tag "${src}" "${dst}" || ! docker push "${dst}"; then
      PUSH_FAILED+=("${dst}")
    fi
  done
}

for tag in "${TAGS[@]}"; do
  push_tag "${tag}"
done

if [ ${#PUSH_FAILED[@]} -gt 0 ]; then
  echo "" >&2
  echo "以下镜像推送失败（请先 docker login 对应仓库）:" >&2
  printf '  - %s\n' "${PUSH_FAILED[@]}" >&2
  exit 1
fi

echo ""
echo "构建并推送完成:"
for tag in "${TAGS[@]}"; do
  echo "  docker.io/${IMAGE}:${tag}"
done
for tag in "${TAGS[@]}"; do
  echo "  ghcr.io/${IMAGE}:${tag}"
done
ALI_SEEN=()
for tag in "${TAGS[@]}"; do
  ali="$(aliyun_tag "${tag}")"
  for seen in ${ALI_SEEN[@]+"${ALI_SEEN[@]}"}; do
    if [ "${seen}" = "${ali}" ]; then
      continue 2
    fi
  done
  ALI_SEEN+=("${ali}")
  echo "  ${ALIYUN_REGISTRY}/${ALIYUN_NAMESPACE}/${ALIYUN_REPO}:${ali}"
done