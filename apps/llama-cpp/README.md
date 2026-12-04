## 使用说明
本模型支持本地部署和容器部署

本地部署,到这里下载对应的可执行文件
https://github.com/tekintian/llama.cpp

如:
https://github.com/tekintian/llama.cpp/releases/download/v1.5.9/llama-cpp_static_v159.82380db.-Centos7-x86_64.zip

然后只需要解压 llama-server 文件到你的宿主机,然后在管理面板里面指定路径即可


容器 ghcr.io/tekintian/llama-cpp-server:v1.5.9-alpine





https://github.com/ggml-org/llama.cpp/pkgs/container/llama.cpp/versions


## 模型库

llama.cpp 支持 [gguf](https://modelscope.cn/) 上提供的一系列模型

> 注意：您应该至少有 8 GB 可用 RAM 来运行 7B 型号，16 GB 来运行 13B 型号，32 GB 来运行 33B 型号。

## 产品介绍

轻量级 llama.cpp 服务端镜像，基于 Alpine 3.19 构建，集成 OpenBLAS 加速，默认静态编译最小体积优化。适配 x86_64 通用架构，支持 GGUF 模型推理，提供 HTTP API 服务，开箱即用且体积精简。

