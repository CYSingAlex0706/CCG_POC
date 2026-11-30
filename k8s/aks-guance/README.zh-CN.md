# 将已有 Azure SQL 的 AKS 应用接入观测云

[全栈可观测接入图文 SOP](docs/SOP.zh-CN.md) · [English SOP](docs/SOP.en.md)


应用镜像的独立源码位于 `app/`，业务代码和依赖锁定文件取自纯净版本 `c047495`。在 Linux/amd64 AKS 上准备好可连通、已含业务表和数据的 Azure SQL，即可在新的业务命名空间安装。

1. **选择目标。** 在已登录 Azure CLI 和 kubectl 的发布机拉取合并后的主线，进入 `k8s/aks-guance`。按英文指南的第一组命令设置 AKS 上下文、集群名、业务命名空间、ACR、环境标签和香港工作空间 Web RUM 应用 ID。确认 ACR 支持云构建，AKS 节点有拉取镜像的权限。
2. **首次接入。** 新环境先将 Azure SQL 的 `DB_HOST`、`DB_NAME`、`DB_USER`、`DB_PASSWORD` 存入 `aks-sales-sql` Secret，再在业务命名空间创建 `aks-sales-browser` Secret，键为 `client-token`。首次安装 DataKit 时，在 `datakit` 命名空间创建 `guance-dataway` Secret，键为 `url`。直接复制[安装命令](README.md#2-configure-the-platform-once)即可交互输入。新集群可以应用渲染后的清单。已有采集器的共享集群由平台管理员合并应用注入规则、日志过滤和解析配置。Azure SQL 指标通过观测云「云账号管理」授权读取，并将 SQL Servers 内置视图绑定到 `ccg-aks-sales-api-mssql`。
3. **每次发布。** 在上述目录运行 `./release.sh deploy`。脚本在 ACR 构建独立应用，并按摘要发布到 AKS。新环境自动创建 Deployment 和端口为 80 的 ClusterIP Service，可用[端口转发命令](README.md#3-release-a-merged-revision)访问销售页，或接到客户的 Ingress。已有同名纯净应用时沿用其 SQL 配置和 Service。多个环境复用同一镜像时，构建机先运行 `./release.sh build-image`，发布方将输出的完整地址设为 `RELEASE_IMAGE`，再运行 `./release.sh deploy`。
4. **验收。** 发布机自动检查数据库读取、RUM 配置和 ddtrace 注入。打开现有的 `/sales.html` 并查询一份单据，在观测云依次检查会话重放、API 链路、MSSQL 子调用和相同 trace_id 的日志。链路详情应可查看主机、Pod 以及绑定的 SQL 指标视图。
5. **回滚。** 若发布后的检查失败，按[回滚命令](README.md#3-release-a-merged-revision)查看 Deployment 历史并恢复上一版。平台配置与应用版本分开管理。
