#!/bin/bash
set -eo pipefail

# ====================== 配置区域（你可以按需修改）======================
DOCKERHUB_REPO="tekintian/openresty"                       # docker.io 仓库（compose 默认引用这个）
GHCR_OWNER="tekintian"                                     # ghcr 用户名
GHCR_REPO="openresty"                                      # ghcr 仓库名
ALIYNS_REGISTRY="registry.cn-hangzhou.aliyuncs.com"
ALIYNS_NAMESPACE="alpine-docker"                           # 阿里云命名空间
ALIYNS_REPO="openresty"                                    # 阿里云仓库名

# 推送目标：默认三个仓库全推，可用 PUSH_TARGETS 环境变量裁剪
PUSH_TARGETS="${PUSH_TARGETS:-dockerhub ghcr aliyun}"
# ======================================================================

# ---------- 推送策略 ----------
# 默认同时推「精确构建标签」（带日期 + 提交短哈希）和「普通标签」（1.31.9.1-alpine / 1.31），
# 三仓库各一份，即每个平台至少 2 个标签。
# latest 默认不推，需显式 --latest。
PLAN_ONLY=0
PUSH_LATEST=0
PUSH_FLOAT=1

while [ $# -gt 0 ]; do
    case "$1" in
        --plan)      PLAN_ONLY=1; shift ;;
        --latest)    PUSH_LATEST=1; shift ;;
        --no-latest) PUSH_LATEST=0; shift ;;
        --float)     PUSH_FLOAT=1; shift ;;
        --no-float)  PUSH_FLOAT=0; shift ;;
        *)           break ;;
    esac
done

if [ $# -lt 1 ]; then
    echo "用法: $0 [--plan] [--latest] [--no-float] <源镜像名> <精确构建标签...>"
    echo ""
    echo "默认：精确构建标签（带日期 + sha）+ 普通标签（1.31.9.1-alpine / 1.31），三仓库各一份"
    echo "  --latest    额外覆盖推送 latest（默认不推）"
    echo "  --no-float  只推精确构建标签，不推普通标签"
    echo ""
    echo "示例:"
    echo "  $0 tekintian/openresty:1.31.9.1-alpine tekintian/openresty:1.31.9.1-alpine-20261201-f4a7617"
    echo "  $0 --latest tekintian/openresty:1.31.9.1-alpine tekintian/openresty:1.31.9.1-alpine-20261201-f4a7617"
    echo "  $0 --plan tekintian/openresty:1.31.9.1-alpine tekintian/openresty:1.31.9.1-alpine-20261201-f4a7617"
    exit 1
fi

SRC_IMAGE="$1"
shift
EXTRA_TAGS=("$@")

IMAGE_TAG="${SRC_IMAGE##*:}"

MAJOR_VERSION=$(echo "$IMAGE_TAG" | grep -oE '^[0-9]+\.[0-9]+' || true)
if [ -z "$MAJOR_VERSION" ]; then
    echo "错误：无法从 tag 中解析大版本号，格式必须是 x.y.z-xxx"
    exit 1
fi

has_target() {
    case " ${PUSH_TARGETS} " in
        *" $1 "*) return 0 ;;
        *) return 1 ;;
    esac
}

repo_refs() {
    local suffix="$1"
    if has_target dockerhub; then echo "docker.io/${DOCKERHUB_REPO}:${suffix}"; fi
    if has_target ghcr; then echo "ghcr.io/${GHCR_OWNER}/${GHCR_REPO}:${suffix}"; fi
    if has_target aliyun; then echo "${ALIYNS_REGISTRY}/${ALIYNS_NAMESPACE}/${ALIYNS_REPO}:${suffix}"; fi
}

# ---------- 汇总待推送后缀 ----------
# 1) 精确构建标签（默认必推）
PRECISE_SUFFIXES=()
for t in "${EXTRA_TAGS[@]}"; do
    suffix="${t##*:}"
    case "${suffix}" in
        "${IMAGE_TAG}"|"${MAJOR_VERSION}"|latest)
            echo "  ⏭  跳过与浮动标签重名的标签: ${suffix}"
            continue
            ;;
    esac
    PRECISE_SUFFIXES+=("${suffix}")
done

if [ "${#PRECISE_SUFFIXES[@]}" -eq 0 ]; then
    echo "错误：未提供精确构建标签（带日期 + sha），拒绝推送浮动标签冒充构建产物"
    echo "      请传入如 tekintian/openresty:${IMAGE_TAG}-20261201-f4a7617"
    exit 1
fi

# 2) 浮动标签（可选，默认不推）
FLOAT_SUFFIXES=()
if [ "${PUSH_FLOAT}" -eq 1 ]; then
    FLOAT_SUFFIXES=("${IMAGE_TAG}" "${MAJOR_VERSION}")
fi

# 3) latest（可选，默认不推）
OPT_SUFFIXES=()
if [ "${PUSH_LATEST}" -eq 1 ]; then
    OPT_SUFFIXES+=("latest")
fi

SUFFIXES=("${PRECISE_SUFFIXES[@]}" "${FLOAT_SUFFIXES[@]}" "${OPT_SUFFIXES[@]}")

TOTAL_REFS=0
for s in "${SUFFIXES[@]}"; do
    TOTAL_REFS=$((TOTAL_REFS + $(repo_refs "$s" | wc -l | tr -d ' ')))
done

# ---------- 打印推送计划 ----------
echo "================================================"
echo "🔧 镜像同步"
echo "源镜像: $SRC_IMAGE"
echo "大版本: $MAJOR_VERSION"
echo "目标仓库: ${PUSH_TARGETS}"
echo "浮动标签: $([ "${PUSH_FLOAT}" -eq 1 ] && echo '开启（默认）' || echo '关闭（--no-float）')"
echo "latest:  $([ "${PUSH_LATEST}" -eq 1 ] && echo '开启' || echo '关闭（加 --latest 开启）')"
echo "================================================"
echo ""
echo "📋 推送计划（共 ${TOTAL_REFS} 个引用）:"

echo ""
echo "  【必推】精确构建标签（${#PRECISE_SUFFIXES[@]} 个 × 每仓库）:"
for s in "${PRECISE_SUFFIXES[@]}"; do
    while IFS= read -r ref; do echo "    - ${ref}"; done < <(repo_refs "$s")
done

if [ "${PUSH_FLOAT}" -eq 1 ]; then
    echo ""
    echo "  【必推】普通标签（${#FLOAT_SUFFIXES[@]} 个 × 每仓库）:"
    for s in "${FLOAT_SUFFIXES[@]}"; do
        while IFS= read -r ref; do echo "    - ${ref}"; done < <(repo_refs "$s")
    done
else
    echo ""
    echo "  【普通标签】已跳过（--no-float）"
fi

if [ "${PUSH_LATEST}" -eq 1 ]; then
    echo ""
    echo "  【可选】latest 覆盖:"
    while IFS= read -r ref; do echo "    - ${ref}"; done < <(repo_refs "latest")
else
    echo ""
    echo "  【可选】latest 覆盖: 已跳过（加 --latest 开启）"
fi
echo ""

if [ "${PLAN_ONLY}" -eq 1 ]; then
    echo "（--plan 模式，未实际推送）"
    exit 0
fi

# 推送前确认源镜像本地存在，避免中途失败
if ! docker image inspect "${SRC_IMAGE}" >/dev/null 2>&1; then
    echo "错误：本地不存在镜像 ${SRC_IMAGE}"
    echo "      请先执行 ./build.sh 构建，或确认 tag 是否正确"
    exit 1
fi

# ---------- 实际推送 ----------
PUSHED_REFS=()

# 把镜像名规范化为 docker 的完整形式，便于和派生的仓库引用做比较
# tekintian/openresty:1.31.9.1-alpine -> docker.io/tekintian/openresty:1.31.9.1-alpine
normalize_ref() {
    local ref="$1"
    local name="${ref%:*}"
    local tag="${ref##*:}"
    case "${name}" in
        */*) ;;
        *) name="library/${name}" ;;
    esac
    case "${name}" in
        *.*/*|localhost/*) ;;
        *) name="docker.io/${name}" ;;
    esac
    echo "${name}:${tag}"
}

SRC_IMAGE_NORMALIZED="$(normalize_ref "${SRC_IMAGE}")"

push_suffix() {
    local suffix="$1"
    local refs=()
    local ref

    while IFS= read -r ref; do refs+=("${ref}"); done < <(repo_refs "$suffix")

    for ref in "${refs[@]}"; do
        if [ "$(normalize_ref "${ref}")" = "${SRC_IMAGE_NORMALIZED}" ]; then
            continue
        fi
        docker tag "${SRC_IMAGE}" "${ref}"
    done
    for ref in "${refs[@]}"; do
        echo "  ⬆️  push ${ref}"
        docker push "${ref}"
    done
    # 清理临时别名；但绝不能删掉源镜像自身的引用，否则后续标签会失去 tag 来源
    for ref in "${refs[@]}"; do
        if [ "$(normalize_ref "${ref}")" = "${SRC_IMAGE_NORMALIZED}" ]; then
            continue
        fi
        docker rmi "${ref}" >/dev/null 2>&1 || true
    done

    PUSHED_REFS+=("${refs[@]}")
}

echo "📦 开始推送 ..."

echo ""
echo "  ── 精确构建标签（带日期 + sha）──"
for s in "${PRECISE_SUFFIXES[@]}"; do push_suffix "$s"; done

if [ "${PUSH_FLOAT}" -eq 1 ]; then
    echo ""
    echo "  ── 普通标签 ──"
    for s in "${FLOAT_SUFFIXES[@]}"; do push_suffix "$s"; done
fi

if [ "${PUSH_LATEST}" -eq 1 ]; then
    echo ""
    echo "  ── latest 覆盖 ──"
    push_suffix "latest"
fi

echo ""
echo "✅ 所有镜像同步完成（共 ${#PUSHED_REFS[@]} 个引用）"
