## Gogs 简介

**Gogs（Go Git Service）** 是一款用 Go 语言编写的**轻量级、自托管（自助式）Git 服务**，采用 MIT 开源协议。它的目标是以最简单、最快速、最轻松的方式搭建私有的 Git 代码托管服务，让个人和中小团队在自有服务器上运行一个功能完备的代码管理平台[citation:4][citation:11]。

**核心特点：**

- **轻量低耗**：单个二进制文件即可运行，空载内存约 50～100MB，最低 512MB 内存（甚至有 64MB 容器运行案例）即可流畅工作，树莓派、NAS 均可承载[citation:8][citation:10]
- **跨平台**：Go 语言支持的所有平台均可运行，包括 Linux、macOS、Windows 及 ARM 架构[citation:2][citation:4]
- **极易安装**：提供二进制包、Docker、Vagrant、包管理器等多种部署方式，Web 向导式初始化[citation:2][citation:3]
- **功能完备**：仓库管理、Issue（工单）、Pull Request（合并请求）、Wiki、受保护分支、Web 编辑器、Git LFS、Webhooks、组织/团队权限等[citation:4][citation:10]
- **多种数据库与认证**：支持 SQLite3、MySQL、PostgreSQL、TiDB；认证支持 LDAP、SMTP、反向代理、OAuth2、双因素认证[citation:3][citation:4]
- **多语言**：内置超过 31 种语言的本地化界面[citation:4]

**定位**：并非要替代功能最全面的 GitLab，而是专注成为**最易于部署和运行的私有 Git 托管方案**，适合个人开发者、小型团队和资源有限的环境[citation:5]。

- 项目地址：https://github.com/gogs/gogs
- 官网/文档：https://gogs.io/


