# 将已有 Azure SQL 的 AKS 应用接入观测云

适用于已运行的 Linux/amd64 工作负载 `properties-web-node`，容器名为 `web`，Pod 标签为 `app=properties-web-node`。先通过现有入口打开销售页，确认可以读取 Azure SQL 中的单据。

1. **选择目标。** 在已登录 Azure CLI 和 kubectl 的发布机拉取合并后的主线，进入 `k8s/aks-guance`。按英文指南的第一组命令设置 AKS 上下文、集群名、业务命名空间、ACR、环境标签和香港工作空间 Web RUM 应用 ID。确认 ACR 支持云构建，AKS 节点有拉取镜像的权限。
2. **首次接入。** 在业务命名空间创建 `aks-sales-browser` Secret，键为 `client-token`。首次安装 DataKit 时，在 `datakit` 命名空间创建 `guance-dataway` Secret，键为 `url`。直接复制[安装命令](README.md#2-configure-the-platform-once)即可交互输入。新集群可以应用渲染后的清单。已有采集器的共享集群由平台管理员合并应用注入规则、日志过滤和解析配置。Azure SQL 指标通过观测云「云账号管理」授权读取，并将 SQL Servers 内置视图绑定到 `ccg-aks-sales-api-mssql`。
3. **每次发布。** 在上述目录运行 `./release.sh deploy`。脚本先确认原应用的 MSSQL 健康状态，再从当前 Git 提交构建 ACR 镜像，按摘要滚动发布。数据库连接、业务 Service 和公网访问规则沿用原配置。
4. **验收。** 发布机自动检查数据库读取、RUM 配置和 ddtrace 注入。打开现有的 `/sales.html` 并查询一份单据，在观测云依次检查会话重放、API 链路、MSSQL 子调用和相同 trace_id 的日志。链路详情应可查看主机、Pod 以及绑定的 SQL 指标视图。
5. **回滚。** 若发布后的检查失败，按[回滚命令](README.md#3-release-a-merged-revision)查看 Deployment 历史并恢复上一版。平台配置与应用版本分开管理。
