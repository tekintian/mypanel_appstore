## Introduction

**Gogs (Go Git Service)** is a **lightweight, self-hosted Git service** written in Go, released under the MIT license. Its goal is to provide the simplest, fastest and most painless way to set up a private Git hosting service, letting individuals and small teams run a fully functional code management platform on their own servers.

**Key Features:**

- **Lightweight & low footprint**: A single binary that runs with ~50–100MB memory (some users run it in a 64MB container); works well on a Raspberry Pi or NAS[citation:8][citation:10]
- **Cross-platform**: Runs on every platform Go supports — Linux, macOS, Windows and ARM[citation:2][citation:4]
- **Painless setup**: Binary distribution, Docker, Vagrant and package managers, plus a web-based install wizard[citation:2][citation:3]
- **Feature-complete**: Repository management, Issues, Pull Requests, Wiki, protected branches, web editor, Git LFS, webhooks, organization/team permissions[citation:4][citation:10]
- **Database & auth support**: SQLite3, MySQL, PostgreSQL and TiDB; LDAP, SMTP, reverse proxy, OAuth2 and two-factor authentication[citation:3][citation:4]
- **Localization**: Over 31 languages built in[citation:4]

**Positioning**: Gogs does not aim to replace full-featured platforms like GitLab, but to be the **easiest-to-deploy self-hosted Git solution**, ideal for individual developers, small teams and resource-constrained environments[citation:5].

- Repository: https://github.com/gogs/gogs
- Website / Docs: https://gogs.io/

> 顺带一提：Gogs 的社区分叉 **Gitea** 与其后再度分叉的 **Forgejo** 都是它的后继演进版本，生态活跃度更高，选型时不妨一并比较。
