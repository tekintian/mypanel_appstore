# llama.cpp 镜像（server / full）

面向通用 x86_64 CPU 服务器的 llama.cpp 运行镜像，禁用 `GGML_NATIVE`、不绑定具体指令集，适合自托管、内网部署、边缘小机器。

提供两个变体：

| 变体 | 基座 | 浮动 tag | 内容 | 体积 |
|---|---|---|---|---|
| **server** | Alpine 3.20 | `server` | 仅 `llama-server` + 最小运行时（`libstdc++`、`libgomp`） | 约 48MB |
| **full** | Debian 12 slim | `full` | 全部工具（`llama-server` / `llama-cli` / `llama-quantize` / `llama-bench` / `llama-perplexity` 等）+ Python 模型转换脚本与依赖 | 约 3GB（含 torch） |

`full` 与官方 `ghcr.io/ggml-org/llama.cpp:full` 对齐：`build/bin` 全部二进制、`*.py` 转换脚本、`conversion/`、`gguf-py/`、`requirements/`、`.devops/tools.sh`，并预装 `python3`、`pip` 及 `requirements.txt` 全部依赖。因为 torch 只提供 glibc 轮子，`full` 必须使用 Debian 基座（官方同为 glibc 系）。

`server` 变体只包含可执行文件与最小依赖，模型在运行时通过挂载目录传入，不打进镜像。

## 特性

- `server`：Alpine 3.20，`-Os` + section GC，镜像约 48MB
- `full`：Debian 12 slim，全工具 + Python 转换链路，对齐官方 full 镜像
- 两个变体统一使用 ggml-cpu 自带的 OpenMP 多线程内核，不依赖 OpenBLAS（原因见下文“CPU 后端说明”）
- 通用 x86_64 构建：开启 AVX/AVX2/FMA/SSE4，关闭 AVX512/AMX，可在绝大多数服务器上运行
- 运行参数全部通过环境变量透传，无需改镜像
- 构建脚本兼容 Docker Engine 20.10.x 及更新版本，可一键推送到三个镜像仓库

## 快速开始

### server（推荐用于部署）

```bash
docker run -d --name llama \
  -p 8080:8080 \
  -v /path/to/models:/models:ro \
  -e MODEL_PATH=/models/qwen2.5-0.5b-instruct-q4_k_m.gguf \
  tekintian/llama-cpp:server
```

启动后访问 `http://127.0.0.1:8080/`，自带 Web UI；OpenAI 兼容接口在 `/v1/chat/completions`。

带自定义模板与多槽并发的例子：

```bash
docker run -d --name llama \
  -p 8080:8080 \
  -v /path/to/models:/models:ro \
  -e MODEL_PATH=/models/model.gguf \
  -e CHAT_TEMPLATE=gemma \
  -e CTX_SIZE=16384 \
  -e EXTRA_ARGS='-np 4' \
  tekintian/llama-cpp:server
```

### full（模型转换 / 量化 / 压测）

`full` 的入口是官方 `tools.sh`，用子命令选择工具：

```bash
# 把 HuggingFace 模型转换为 GGUF
docker run --rm -v /path/to/hf:/models tekintian/llama-cpp:full \
  --convert /models/Qwen2.5-0.5B-Instruct --outtype q8_0 --outfile /models/model.gguf

# 量化
docker run --rm -v /path/to/models:/models tekintian/llama-cpp:full \
  --quantize /models/model-f16.gguf /models/model-q4_k_m.gguf q4_k_m

# 跑 llama-cli 对话
docker run --rm -it -v /path/to/models:/models tekintian/llama-cpp:full \
  --run -m /models/model.gguf

# 压测
docker run --rm -v /path/to/models:/models tekintian/llama-cpp:full \
  --bench -m /models/model.gguf

# 启动 server（与 server 变体相同的 llama-server）
docker run -d -p 8080:8080 -v /path/to/models:/models tekintian/llama-cpp:full \
  --server -m /models/model.gguf
```

`tools.sh` 支持：`--convert/-c`、`--quantize/-q`、`--run/-r`、`--run-legacy/-l`、`--bench/-b`、`--perplexity/-p`、`--all-in-one/-a`、`--server/-s`。

## 环境变量

`server` 变体的容器入口是 `start.sh`，它把环境变量翻译成 `llama-server` 参数（`full` 变体走官方 `tools.sh`，不使用下表）：

| 变量 | 默认值 | 对应参数 | 说明 |
|---|---|---|---|
| `MODEL_PATH` | `/models/model.gguf` | `--model` | 模型文件路径（只读挂载即可） |
| `CTX_SIZE` | `4096` | `--ctx-size` | 总上下文长度，多槽时按槽平分 |
| `N_GPU_LAYERS` | `0` | `--n-gpu-layers` | 卸载到 GPU 的层数，纯 CPU 保持 0 |
| `THREADS` | `4` | `--threads` | CPU 线程数，建议等于物理核数 |
| `HOST` | `0.0.0.0` | `--host` | 监听地址 |
| `PORT` | `8080` | `--port` | 监听端口 |
| `CHAT_TEMPLATE` | 空 | `--chat-template` | 聊天模板名或模板文件，留空则用模型内嵌模板 |
| `API_KEY` | 空 | `--api-key` | 设置后所有接口需要 Bearer 鉴权 |
| `EXTRA_ARGS` | 空 | 原样追加 | 透传任意 llama-server 参数，如 `-np 4 --no-mmap` |

关于 `CTX_SIZE` 与多槽：`CTX_SIZE` 是**总**上下文长度，开启 `-np N` 后按槽平分。例如 `CTX_SIZE=16384` + `-np 4`，每槽 4096。单个请求的 prompt 与生成长度之和不能超过每槽长度，超出时服务端返回 400 并提示 `request exceeds the available context size`，这是正常限流行为。

## 构建

脚本的源码来源只有两种模式：

- **未设置 `LLAMA_SRC`**（默认）：直接从 `LLAMA_REPO` 浅克隆 `LLAMA_REF` 指定的分支/标签，无需本地源码
- **设置了 `LLAMA_SRC`**：使用该本地目录，优先硬链接（跨文件系统时自动改为复制），不访问网络

构建完成后默认推送到 Docker Hub、GHCR、阿里云三个仓库。

```bash
chmod +x build.sh

./build.sh                                # server 变体（Alpine），远程浅克隆 master，构建并推送三仓
./build.sh Dockerfile.debian              # server 变体（Debian），tag 后缀变为 -server-debian
./build.sh Dockerfile.full                # full 变体（Debian），全工具 + Python 转换链路
LLAMA_REF=v1.0.0 ./build.sh               # 远程模式，拉取指定标签/分支/提交号
LLAMA_SRC=/path/to/llama.cpp ./build.sh   # 本地模式，用本地源码（不联网）
PUSH_TARGETS="dockerhub ghcr" ./build.sh  # 只推指定仓库
PUSH_TARGETS="" ./build.sh                # 只构建不推送（本地验证用）
```

变体由传入的 Dockerfile 文件名决定，每个变体产出多个 tag：

| 传入 | flavor / distro | 版本 tag | 浮动 tag | 别名 tag |
|---|---|---|---|---|
| `Dockerfile.alpine`（默认） | server / alpine | `<version>-server-alpine` | `server` | `server-alpine` |
| `Dockerfile.debian` | server / debian | `<version>-server-debian` | `server-debian` | —（与浮动 tag 相同） |
| `Dockerfile.full` | full / debian | `<version>-full-debian` | `full` | `full-debian` |

别名 tag 是 `flavor-distro` 组合，与已有 tag 重复时自动跳过，不会重复构建。

远程模式需要宿主机安装 `git`；`LLAMA_REF` 可以是分支名、标签或提交号（提交号会走 `clone` + `fetch FETCH_HEAD` 的退化路径）。

可选变量：

| 变量 | 默认值 | 说明 |
|---|---|---|
| `IMAGE` | `tekintian/llama-cpp` | 镜像仓库名 |
| `LLAMA_SRC` | 空 | 本地 llama.cpp 源码目录；留空则使用远程仓库 |
| `LLAMA_REPO` | `https://github.com/tekintian/llama.cpp.git` | 远程仓库地址（远程模式使用） |
| `LLAMA_REF` | `master` | 远程分支/标签/提交号（远程模式使用） |
| `LLAMA_VERSION` | 自动探测 | 显式指定版本号；本地模式用 `git describe`，远程模式用 `ls-remote` 短 hash |
| `PUSH_TARGETS` | `dockerhub ghcr aliyun` | 推送目标，可任意组合；留空只构建 |
| `ALIYUN_REGISTRY` / `ALIYUN_NAMESPACE` / `ALIYUN_REPO` | `registry.cn-hangzhou.aliyuncs.com` / `tekintian` / `ai` | 阿里云仓库坐标 |

版本号解析顺序：`LLAMA_VERSION` 环境变量 > 本地 `git describe`（含 `-dirty`）> 远程 `git ls-remote` 短 hash > `LLAMA_REF` 原文。

产出镜像（每个 tag 在三仓各一份）：

```
# server 变体（Dockerfile.alpine）
docker.io/tekintian/llama-cpp:<version>-server-alpine
docker.io/tekintian/llama-cpp:server
docker.io/tekintian/llama-cpp:server-alpine
ghcr.io/tekintian/llama-cpp:<version>-server-alpine
ghcr.io/tekintian/llama-cpp:server
ghcr.io/tekintian/llama-cpp:server-alpine
registry.cn-hangzhou.aliyuncs.com/tekintian/ai:llama-cpp-<version>-server-alpine
registry.cn-hangzhou.aliyuncs.com/tekintian/ai:llama-cpp-server-alpine

# full 变体（Dockerfile.full）
docker.io/tekintian/llama-cpp:<version>-full-debian
docker.io/tekintian/llama-cpp:full
docker.io/tekintian/llama-cpp:full-debian
ghcr.io/tekintian/llama-cpp:<version>-full-debian
ghcr.io/tekintian/llama-cpp:full
ghcr.io/tekintian/llama-cpp:full-debian
registry.cn-hangzhou.aliyuncs.com/tekintian/ai:llama-cpp-<version>-full-debian
registry.cn-hangzhou.aliyuncs.com/tekintian/ai:llama-cpp-full
registry.cn-hangzhou.aliyuncs.com/tekintian/ai:llama-cpp-full-debian
```

浮动 tag 规则：server/alpine 占用 `server`，full 占用 `full`，其余变体使用 `<flavor>-<distro>`（如 `server-debian`），互不覆盖。阿里云仓库的 tag 统一加 `llama-cpp-` 前缀，避免同一命名空间下多个应用互相覆盖；当两个 tag 映射到同一阿里云 tag 时（如 `server` 与 `server-alpine` 都映射到 `llama-cpp-server-alpine`）只推送一次。

两个变体的构建参数保持一致：都关闭 BLAS、关闭 `GGML_NATIVE`、固定 AVX/AVX2/FMA/SSE4 指令集并禁用 AVX512/AMX，产物可在同一批服务器上互换。Alpine server 变体使用 `-Os` + section GC，体积最小；Debian 变体（server 与 full）使用 `-DCMAKE_BUILD_TYPE=Release`。

## 推送

推送前先登录对应仓库：

```bash
docker login
docker login ghcr.io
docker login registry.cn-hangzhou.aliyuncs.com
```

阿里云仓库不接受 OCI attestation 清单，脚本会在引擎支持时自动追加 `--provenance=false --sbom=false`，避免推送报 `unknown manifest class for application/vnd.oci.empty.v1+json`。

## 兼容性

脚本只使用 `docker build` 的通用参数，不使用 `--build-context`（具名上下文），因此 Docker Engine 20.10.x 及更新版本都可直接构建。

`COPY` 的路径相对**构建上下文**而非宿主机绝对路径，所以脚本会把源码放进一个临时目录（本地模式硬链接/复制，远程模式浅克隆），再补上 `Dockerfile` 与 `start.sh`，用普通上下文 + `COPY . .` 的方式构建。临时目录在脚本退出时自动清理。

## 推送格式与阿里云控制台

Docker 29 起默认启用 containerd 镜像存储（`docker info` 里 `driver-type: io.containerd.snapshotter.v1`），构建与推送产物是 **OCI 媒体类型**（`application/vnd.oci.image.manifest.v1+json` / `application/vnd.oci.image.layer.v1.tar+gzip`）。阿里云容器镜像服务的控制台只解析 **Docker schema2**，因此 OCI 镜像在控制台会显示镜像大小为 `-`、层信息空白——镜像本身并未损坏，`docker pull` 和运行都正常，只是控制台不识别该格式。

脚本的处理方式：

- 检测到 `docker buildx` 可用时，改用 `docker buildx build --output type=image,push=true,oci-mediatypes=false` 一次构建并直推，强制产出 `application/vnd.docker.distribution.manifest.v2+json`，三个仓库统一为 Docker schema2，阿里云控制台可正常显示大小与层信息
- 同时附加 `--provenance=false --sbom=false`，避免生成带 `unknown/unknown` 平台的 attestation 清单
- 没有 buildx 的旧引擎（如 20.10.12）走 `docker build` + `docker tag` + `docker push`；旧引擎使用 overlay2 存储，推送产出的本就是 Docker schema2，阿里云可直接识别
- buildx 推送失败时自动回退到旧引擎路径，并逐个仓库报告失败项

已经以 OCI 格式推送过的旧 tag 需要重新推送一次才会在阿里云控制台恢复显示，例如：

```bash
PUSH_TARGETS=aliyun ./build.sh Dockerfile.debian
```

推送后可用下面的命令确认媒体类型是 Docker schema2：

```bash
docker manifest inspect registry.cn-hangzhou.aliyuncs.com/tekintian/ai:llama-cpp-server-alpine | head -n 3
# 期望: "mediaType": "application/vnd.docker.distribution.manifest.v2+json"
```

## CPU 后端说明

镜像以 `-DGGML_BLAS=OFF` 构建，使用 ggml-cpu 自带的 OpenMP 多线程内核，与官方预编译版一致，不依赖 OpenBLAS。

早期版本启用 OpenBLAS，在单请求下完全正常，但在多槽并发（`-np > 1`）时出现随机段错误（退出码 139）。core dump 的调用栈定位到：

```
llama_context::decode → process_ubatch → ggml_backend_sched_graph_compute_async
  → ggml_backend_blas_graph_compute → cblas_sgemm → sgemm_thread_tn → sgemm_incopy_*
```

即崩溃发生在 ggml 的 BLAS 后端向 OpenBLAS 传参的边界上。BLAS 后端在每个 node 上调用 `openblas_set_num_threads`，改的是进程级全局线程池参数；多槽并发时多个 backend 实例竞争这份全局状态，导致分片边界错乱、数据拷贝越界。换 `OPENBLAS_CORETYPE` 只是挪动触发面，无法修复，因为坏的是传入参数而非内核实现。

结论是稳定性优先，默认关闭 BLAS。代价是可能损失一部分大 batch prompt 处理吞吐；在 Q4 量化 + 小模型场景下 decode 阶段是访存瓶颈，BLAS 收益有限。关闭后镜像从 56MB 降到约 48MB，依赖也更少。

如果确实需要 BLAS，可自行把 `-DGGML_BLAS=OFF` 改回 `-DGGML_BLAS=ON -DGGML_BLAS_VENDOR=OpenBLAS`，并在运行镜像里加装 `openblas`，但要接受多槽并发下的崩溃风险。

## 自检

```bash
# 确认只依赖 libgomp，没有链接 OpenBLAS
docker run --rm --entrypoint sh tekintian/llama-cpp:server -c \
  'ldd /usr/local/bin/llama-server | grep -Ei "openblas|gomp"'

# 确认版本与元信息
docker run --rm --entrypoint sh tekintian/llama-cpp:server -c \
  '/usr/local/bin/llama-server --version; cat /etc/llama_version'
docker image inspect tekintian/llama-cpp:server --format '{{json .Config.Labels}}'
```

并发健康检查：

```bash
for i in $(seq 1 8); do
  curl -s -o /dev/null -w "%{http_code}\n" \
    http://127.0.0.1:8080/v1/chat/completions \
    -H 'Content-Type: application/json' \
    -d '{"messages":[{"role":"user","content":"你好"}],"max_tokens":32}' &
done; wait
```

## 常见问题

**回复里满屏 `<|im_end|>` 或类似特殊 token**

基座（pt）模型没有内嵌 chat template，llama-server 会回落到 ChatML 等默认模板；若模板里的特殊 token 不在词表内，就会被当作普通文本逐字生成，形成死循环。解决办法是换用指令微调（it）模型，或用 `CHAT_TEMPLATE` 显式指定模板（如 `-e CHAT_TEMPLATE=gemma`，也可传模板文件路径）。

**启动报 `libgomp.so.1: No such file or directory`**

说明构建时启用了 OpenMP 但运行镜像缺少 `libgomp`。本镜像已内置，若自行改写 Dockerfile 需保留 `apk add libgomp`（Debian 变体为 `libgomp1`）。

**请求返回 400，日志提示超出上下文**

多槽平分了 `CTX_SIZE`。调大 `CTX_SIZE`，或减少 `-np` 槽数。

**构建报 `linux/limits.h: No such file or directory`**

musl/Alpine 编译缺内核头文件，builder 阶段需安装 `linux-headers`。

**容器内存持续增长**

默认使用 mmap 加载模型，属正常现象；需要严格控制内存时可用 `EXTRA_ARGS='--no-mmap'`。