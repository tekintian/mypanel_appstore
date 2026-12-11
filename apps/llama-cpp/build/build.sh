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

LOCAL_TAG_ARGS=()
for tag in "${TAGS[@]}"; do
  LOCAL_TAG_ARGS+=(-t "${IMAGE}:${tag}")
done

# 阿里云同一命名空间下放多个应用，tag 需带 llama-cpp- 前缀
aliyun_tag() {
  case "$1" in
    server) echo "llama-cpp-server-alpine" ;;
    full)   echo "llama-cpp-full" ;;
    *)      echo "llama-cpp-$1" ;;
  esac
}

has_target() {
  case " ${PUSH_TARGETS} " in
    *" $1 "*) return 0 ;;
    *)        return 1 ;;
  esac
}

PUSH_FAILED=()
for target in ${PUSH_TARGETS}; do
  case "${target}" in
    dockerhub|ghcr|aliyun) ;;
    *) echo "未知推送目标: ${target}" >&2; PUSH_FAILED+=("${target}") ;;
  esac
done

# 各仓库目标名，去重后作为推送 tag 列表
PUSH_NAMES=()
add_push_name() {
  local n="$1" seen
  for seen in ${PUSH_NAMES[@]+"${PUSH_NAMES[@]}"}; do
    if [ "${seen}" = "${n}" ]; then
      return 0
    fi
  done
  PUSH_NAMES+=("${n}")
}
for tag in "${TAGS[@]}"; do
  has_target dockerhub && add_push_name "${IMAGE}:${tag}"
  has_target ghcr      && add_push_name "ghcr.io/${IMAGE}:${tag}"
  has_target aliyun    && add_push_name "${ALIYUN_REGISTRY}/${ALIYUN_NAMESPACE}/${ALIYUN_REPO}:$(aliyun_tag "${tag}")"
done

BUILD_ARGS=(
  --build-arg BUILD_DATE="${BUILD_DATE}"
  --build-arg LLAMA_VERSION="${LLAMA_VERSION}"
  --build-arg LLAMA_REPO="${LLAMA_REPO}"
  --build-arg LLAMA_REF="${LLAMA_REF}"
)

build_local() {
  docker build ${BUILD_FLAGS[@]+"${BUILD_FLAGS[@]}"} \
    -f "${CTX_DIR}/Dockerfile.build" \
    ${LOCAL_TAG_ARGS[@]+"${LOCAL_TAG_ARGS[@]}"} \
    ${BUILD_ARGS[@]+"${BUILD_ARGS[@]}"} \
    "${CTX_DIR}"
}

# 旧引擎（无 buildx）或 buildx 推送失败时的兜底路径：
# 先本地构建，再 docker tag + docker push。
# 旧引擎使用 overlay2 存储，推送产出的本就是 Docker schema2，阿里云可正常识别。
push_legacy() {
  local tag target src dst seen
  local -a done_names=()
  for tag in "${TAGS[@]}"; do
    src="${IMAGE}:${tag}"
    for target in ${PUSH_TARGETS}; do
      case "${target}" in
        dockerhub) dst="${IMAGE}:${tag}" ;;
        ghcr)      dst="ghcr.io/${IMAGE}:${tag}" ;;
        aliyun)    dst="${ALIYUN_REGISTRY}/${ALIYUN_NAMESPACE}/${ALIYUN_REPO}:$(aliyun_tag "${tag}")" ;;
        *)         continue ;;
      esac
      for seen in ${done_names[@]+"${done_names[@]}"}; do
        if [ "${seen}" = "${dst}" ]; then
          continue 2
        fi
      done
      done_names+=("${dst}")
      echo "==> [${target}] ${dst}"
      if [ "${dst}" = "${src}" ]; then
        docker push "${dst}" || PUSH_FAILED+=("${dst}")
      elif ! docker tag "${src}" "${dst}" || ! docker push "${dst}"; then
        PUSH_FAILED+=("${dst}")
      fi
    done
  done
}

PUSHED_OK=0

# 现代引擎（有 buildx）直接用 buildx 构建并推送，并强制 oci-mediatypes=false：
# Docker 29 起默认启用 containerd 镜像存储，构建/推送产物是 OCI 媒体类型，
# 阿里云容器镜像服务的控制台只解析 Docker schema2，OCI 会显示大小为“-”、层信息空白。
if [ -n "${PUSH_TARGETS}" ] && [ ${#PUSH_NAMES[@]} -gt 0 ] && docker buildx version >/dev/null 2>&1; then
  BX_FLAGS=()
  if docker buildx build --help 2>/dev/null | grep -q -- '--provenance'; then
    BX_FLAGS+=(--provenance=false)
  fi
  if docker buildx build --help 2>/dev/null | grep -q -- '--sbom'; then
    BX_FLAGS+=(--sbom=false)
  fi
  NAME_ARGS=()
  for name in "${PUSH_NAMES[@]}"; do
    NAME_ARGS+=(-t "${name}")
  done
  echo "==> 使用 buildx 构建并直推（Docker schema2 媒体类型，兼容阿里云控制台）"
  if docker buildx build ${BX_FLAGS[@]+"${BX_FLAGS[@]}"} \
      -f "${CTX_DIR}/Dockerfile.build" \
      ${NAME_ARGS[@]} \
      ${BUILD_ARGS[@]+"${BUILD_ARGS[@]}"} \
      --output type=image,push=true,oci-mediatypes=false \
      "${CTX_DIR}"; then
    PUSHED_OK=1
    # buildx（docker 驱动）已把镜像加载进本地存储，补上简短本地 tag
    LOCAL_MISSING=0
    for tag in "${TAGS[@]}"; do
      local_name="${IMAGE}:${tag}"
      if [ "${local_name}" = "${PUSH_NAMES[0]}" ]; then
        continue
      fi
      if ! docker tag "${PUSH_NAMES[0]}" "${local_name}" >/dev/null 2>&1; then
        LOCAL_MISSING=1
        break
      fi
    done
    if [ "${LOCAL_MISSING}" = "1" ]; then
      echo "buildx 产物未加载到本地镜像库，补充一次本地构建以生成本地 tag" >&2
      build_local || exit 1
    fi
  else
    echo "buildx 推送失败，回退为 docker build + docker push" >&2
  fi
fi

if [ "${PUSHED_OK}" != "1" ]; then
  build_local || exit 1
  if [ -z "${PUSH_TARGETS}" ]; then
    echo ""
    echo "构建完成（未配置推送目标）:"
    for tag in "${TAGS[@]}"; do
      echo "  ${IMAGE}:${tag}"
    done
    exit 0
  fi
  push_legacy
fi

if [ ${#PUSH_FAILED[@]} -gt 0 ]; then
  echo "" >&2
  echo "以下镜像推送失败（请先 docker login 对应仓库）:" >&2
  printf '  - %s\n' "${PUSH_FAILED[@]}" >&2
  exit 1
fi

echo ""
echo "构建并推送完成:"
for tag in "${TAGS[@]}"; do
  echo "  本地: ${IMAGE}:${tag}"
done
for name in "${PUSH_NAMES[@]}"; do
  echo "  远端: ${name}"
done