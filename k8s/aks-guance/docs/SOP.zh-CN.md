# CCG-高仿真DEMO接入观测云

[简体中文](SOP.zh-CN.md) · [English](SOP.en.md)

**阅读方式。** 这份图文 SOP 记录了 DEMO 的手工接入和验收过程。新环境按[快速部署指南](../README.zh-CN.md)准备凭据、安装组件和发布应用，再按下文的控制台截图配置 RUM、Azure SQL 和链路视图，并完成验收。资源名和验收记录均为 DEMO 示例。


适用对象：在既有 AKS 业务系统上首次接入观测云的交付工程师。以下操作以华懋物业销售应用为例，从已可用的页面和 Azure SQL 单库开始。

# 准备工作

## 版本说明

本次选用 GitHub 提交 [`c047495`](https://github.com/CYSingAlex0706/CCG_POC/tree/c0474954a0f99882d0a468ec6557daedcfa76a25/NodeJS_MSSQL)。此版本已合并 PR #2，保留销售页、故障注入台和应用自己的遥测。浏览器向同源 `/api/rum` 发送数据；观测云 SDK 在后续接入步骤中添加。

| 项目 | 说明 |
| --- | --- |
| AKS / runtime | v1.36.5 · Ubuntu 24.04 · containerd · linux/amd64 |
| RUM / APM | CCG_AKS_SALES_HK · ccg-aks-sales-web · ccg-aks-sales-api |
| MSSQL / logs | ccg-aks-sales-api-mssql · source=ccg-aks-sales-api |
| Environment / version | aks-poc · c047495-aks1 |
| Cluster / workspace | aks-chinachem-hk-poc · chinachemgroup_poc |

沿用香港工作空间；新环境按 app_id、service、env 和集群名隔离。在另一个现场复现时，先约定唯一命名，再同步修改 SDK、Operator、日志注解和 Azure 云账号集成配置。

## 部署架构说明

Node.js 应用部署在 AKS 上，通过 Azure 公网负载均衡器提供服务，数据库使用 Azure SQL Database。

![实施前架构](Images_attachments/image%201.png)

## 将DEMO应用运行在Azure上

从已加入允许列表的出口 IP 打开客户自己的销售页。文中的 sales.example.com 代表客户应用域名。

![Azure 上的销售页](Images_attachments/image.png)

### 连接集群并记录当前版本

克隆仓库后，在仓库中打开终端。以下命令在同一 Bash 会话执行。管理机需要 Azure CLI、kubectl、Git；构建机需要 Linux amd64 Docker 或等效的 Buildx 环境及 ACR 推送权限。

```bash
cd "$(git rev-parse --show-toplevel)/k8s/aks-guance/docs"
export KIT="$PWD" RG=aks-chinachem-hk-poc AKS=aks-chinachem-hk-poc
export ACR=akschinachemhkpocregistry NS=ccg-test APP=properties-web-node
export KUBECONFIG="$HOME/.kube/ccg-aks.config"
mkdir -p "$HOME/.kube"
az login
az account show --query '{subscription:name,id:id}' -o table
az aks get-credentials -g "$RG" -n "$AKS" --file "$KUBECONFIG"
kubectl config current-context
kubectl get nodes -o wide
kubectl -n "$NS" get deploy "$APP"
kubectl -n "$NS" rollout history deploy/"$APP"
kubectl auth can-i create mutatingwebhookconfigurations
kubectl auth can-i create clusterroles
```

如订阅不对，先运行 `az account set --subscription <ID>`，再获取凭据。记录当前 Deployment revision 供回退。访问销售页应看到数据库中的 8 条演示记录；客户自有数据以现场记录数为准。

# 接入工作

## 目标接入架构

![接入后的目标架构](Images_attachments/flow-zh.png)

[打开可编辑的 draw.io 源图](Images_attachments/flow-zh.drawio)

沿黑色实线可以跟随一次销售页请求，从浏览器经过公网负载均衡器进入 Node.js Pod，再访问 Azure SQL。青绿色虚线表示观测数据流向香港工作空间；灰色点线表示 AKS 创建 Pod 时，Operator 向应用注入 dd-trace。

| 观测数据 | 上报路径 |
| --- | --- |
| RUM、会话重放 | 浏览器 RUM SDK → RUM OpenWay → 香港工作空间 |
| API 与 MSSQL 调用链、容器 stdout/stderr | Web Pod → 集群内 DataKit → DataWay → 香港工作空间 |
| 节点与 Pod 指标 | AKS 节点上的 DataKit DaemonSet → DataWay → 香港工作空间 |
| Azure SQL 平台指标 | Azure Monitor → 观测云「云账号管理」下的 Azure SQL Servers 集成 → 香港工作空间 |

## 接入RUM并启用Session Replay

### 步骤说明

登录香港控制台，选择 chinachemgroup_poc，打开「用户访问监测 → 应用列表」。本环境打开「华懋 AKS · 香港物业销售」；全新工作空间点击新建应用，类型选择 Web，填写应用名称和唯一应用 ID，保存并进入接入配置。

选择 **手动接入 → 使用公网 DataWay → CDN 异步载入**。浏览器将 RUM 和会话重放直接上报到香港站点。下图截自华懋 AKS 应用的实际配置页。

![公网 DataWay 接收地址及已选中的 CDN 异步载入](Images_attachments/rum-public-dataway.png)

在生成的代码中核对 `applicationId` 为 `CCG_AKS_SALES_HK`。新接入时复制当前应用页面显示的 `site`。本次截图显示 `https://cn6-rum-openway.guance.com`；已部署并验收的演示应用使用 `https://cn6-rum-openway.guance.one`。

![实际应用配置中的 applicationId 与 site](Images_attachments/rum-app-site.png)

复制此 Web 应用的 **Client Token**，执行以下命令，在隐藏输入提示处粘贴。

```bash
cd "$KIT"
bash manifests/set-secret.sh browser
```

控制台模板显示会话采样率 **100%**、重放采样率 **70%**。按本次要求，在应用实际加载的 SDK 配置中将**两项都设为 100%**，并设置 `defaultPrivacyLevel=mask-user-input`。

![控制台模板中的会话采样和重放采样字段](Images_attachments/rum-sampling.png)

| 项目 | 说明 |
| --- | --- |
| applicationId / service | CCG_AKS_SALES_HK / ccg-aks-sales-web |
| site | https://cn6-rum-openway.guance.one |
| sessionSampleRate / sessionReplaySampleRate | 100 / 100 |
| defaultPrivacyLevel | mask-user-input |
| tracingSampleRate / traceType | 100 / w3c_traceparent |
| allowedTracingUrls | window.location.origin + '/api/' |

应用补丁 `manifests/application-source.patch` 为四个静态 HTML 入口和 /legacy 增加 async CDN 与本地初始化脚本。在 onReady 内初始化后调用 startSessionReplayRecording()。浏览器只向同源 /api/ 注入追踪头；SDK 就绪前发出的请求可能早于注入。

[Guance · Web SDK](https://docs.guance.com/real-user-monitoring/web/app-access/)

### 预期结果

脱敏验收：在临时输入框键入合成测试值。解码本次浏览器重放片段后，确认输入事件包含掩码，未出现测试明文。检查结果存放在 evidence/privacy.json。

发布应用后，浏览器应向香港 RUM 和 Replay 接口上报数据；完整验证见「验证工作」。

## 在AKS集群中安装DataKit

### 步骤说明

在香港工作空间打开「集成 → DataKit」，选择 Kubernetes / DaemonSet。复制安装指引中的完整 DataWay 写入地址，保留 token 查询参数。在管理机用[凭据录入脚本](manifests/set-secret.sh)创建 Secret，再部署附件 [datakit.yaml](manifests/datakit.yaml)。

```bash
cd "$KIT"
kubectl create namespace datakit --dry-run=client -o yaml | kubectl apply -f -
bash manifests/set-secret.sh dataway
kubectl apply -f manifests/datakit.yaml
kubectl -n datakit rollout status ds/datakit --timeout=5m
kubectl -n datakit get ds,svc
```

![图 3　香港控制台左侧导航节选。前端应用从「用户访问监测」进入，DataKit 安装指引从「集成」进入。](Images_attachments/console-nav.png)

图 3　香港控制台左侧导航节选。前端应用从「用户访问监测」进入，DataKit 安装指引从「集成」进入。

#### 与官方初始清单相比

| 项目 | 说明 |
| --- | --- |
| ENV_DEFAULT_ENABLED_INPUTS | 保留 dk、cpu、mem、disk、diskio、net、system、hostobject；增加 ddtrace 和 ebpf。移除 statsd、swap、host_processes、kubernetesprometheus。 |
| datakit-conf / aks.conf | container 由显式配置启用，60 秒采样；打开容器、K8s、Pod 指标和节点本地模式。将节点 /run/containerd 挂到 /var/run/containerd。 |
| ENV_DATAWAY / tags | 从 aks-hk-dataway 的 url 键读取。集群名、选举范围和标签使用 aks-chinachem-hk-poc。 |
| container_include_log | 仅匹配 image:*chinachem/properties-web*。web 注解指定 source、service 和日志解析脚本，处理两路容器输出。 |

### 预期结果

验收：DaemonSet 的 DESIRED、READY 和 AVAILABLE 数量应一致。本次为 1/1。DataKit 1.94.6 在集群内通过 9529 接收数据。

[Guance · Kubernetes DaemonSet](https://docs.guance.com/datakit/datakit-daemonset-deploy/) · [官方标准清单](https://static.guance.com/datakit/datakit.yaml)

## 安装DataKit Operator

### 步骤说明

部署附件 [operator.yaml](manifests/operator.yaml)。相对官方 v1.10.1 默认配置，本次只启用 Node.js dd-trace 注入，按下表匹配新建 Pod。Webhook 采用 `failurePolicy: Fail`，因此先确认 Operator 就绪，再发布应用。

```bash
cd "$KIT"
kubectl apply -f manifests/operator.yaml
kubectl -n datakit rollout status deploy/datakit-operator --timeout=5m
kubectl get mutatingwebhookconfiguration datakit-operator-mutation
kubectl -n datakit get endpointslices
```

| 项目 | 说明 |
| --- | --- |
| Operator / init image | v1.10.1 / dd-lib-js-init:5.102.0 |
| Namespace / Pod label | ccg-test / admission.datakit/ddtrace-language=nodejs |
| DD_SERVICE / DD_ENV | ccg-aks-sales-api / aks-poc |
| DD_TRACE_AGENT_URL | http://datakit-service.datakit.svc.cluster.local:9529 |
| DD_TRACE_SAMPLE_RATE / DD_TRACE_128_BIT_TRACEID_LOGGING_ENABLED | 1 / true |

#### 日志如何获得同一个 trace_id

Operator 把探针装入 /datadog-lib。应用使用同一份 dd-trace，从当前活动 span 调用 tracer.inject(context, "log", carrier)，将 carrier.dd 写入 JSON 日志。请求中间件在响应完成前保存上下文，所以 finish 回调仍能写出 trace_id、span_id。

web Pod 通过 Downward API 提供 Pod 名、命名空间和节点名；DD_TAGS 携带这些值。DataKit 的 ccg-aks-sales.p 将日志 JSON 中的 ID、msg、level 和 ctx.path 提取为可查询字段。MSSQL 服务名称由驱动探针自动产生。

[Guance · DataKit Operator](https://docs.guance.com/datakit/datakit-operator/) · [官方标准清单](https://static.guance.com/datakit-operator/datakit-operator.yaml)

#### 发布带观测功能的应用

使用本次 ACR 中已发布的镜像时，在管理机运行[发布脚本](manifests/deploy-web.sh)：

```bash
cd "$KIT"
bash manifests/deploy-web.sh c047495-aks1
```

客户需要自行构建镜像时，使用[源码补丁](manifests/application-source.patch)，按[构建与发布步骤](manifests/build-image-zh.md)操作。

[业务 Deployment 补丁](manifests/web-observed.patch.yaml)设置注入标签、日志注解、节点/Pod 环境变量及前端 Client Token 挂载。若容器名或镜像仓库不同，需同步修改 containers[].name、`datakit/<容器名>.logs`、镜像过滤和部署脚本。

### 预期结果

新 Pod 中可见 `datakit-lib-init`。刷新销售列表后，可在 `ccg-aks-sales-api` 中找到 API 请求，并沿链路查看独立的 `ccg-aks-sales-api-mssql` 调用。

## 通过观测云「云账号管理」接入 Azure SQL 监控

### 步骤说明

1. 使用拥有者或管理员账号进入观测云香港站点的 `chinachemgroup_poc` 工作空间，确认已开通托管版 DataFlux Func。
2. 在 Azure 门户打开 **Microsoft Entra ID → App registrations**，取得应用的 **Application (client) ID**、**Directory (tenant) ID** 和客户端密钥的 **Value**。进入 **Subscriptions → 目标订阅 → Access control (IAM)**，记录订阅 ID。本次 POC 在 **Resource groups → aks-chinachem-hk-poc → Access control (IAM)** 为此应用授予 **Monitoring Reader**。
3. 在观测云进入 **集成 → 云账号管理 → 新建云账号 → Azure**。香港 East Asia 选择**国际区**，填写租户 ID、客户端 ID、密钥值和账号别名。点击**测试**，成功后保存。
4. 确认保存后的云账号状态为**可用**，打开该账号的**集成**页签。在 **Azure SQL Servers** 一行点**安装**，核对选中的云账号为 `CCG_AKS_SQL_HK`。保留 CPU、物理数据读取、日志写入、会话数、存储等指标，将**采集频率**设为 **1 分钟**，点击**安装云采集器**。
5. 回到**已安装**列表，确认出现 **Azure SQL Servers**。进入**指标**，选择 `azure_sql_servers_databases`，按 `account_name=CCG_AKS_SQL_HK` 和 `resource_name=properties` 筛选，核对指标的完整 `resource_id` 指向目标服务器和数据库。

### 预期结果

能查到该数据库的新指标点，例如 CPU 使用率 `cpu_percent_average`、物理数据读取率 `physical_data_read_percent_average` 和日志写入率 `log_write_percent_average`。选择同一资源、时段和聚合方式，与 Azure Monitor 核对。APM 中的 `ccg-aks-sales-api-mssql` 仍用于查看 Node.js 发起的 SQL 调用。本次已按一分钟周期接入并完成验收。在「指标」选择 `azure_sql_servers_databases`，筛选 `account_name=CCG_AKS_SQL_HK` 和 `resource_name=properties`。香港时间 2026-11-30 16:58 的上述三项指标均已与 Azure Monitor 同分钟数据核对。旧 AKS 采集任务已暂停。[验收记录](evidence/azure-sql-cloud.json)

[观测云 Azure 云账号授权](https://docs.guance.com/cloud-account/azure/) · [Azure SQL Servers 集成说明](https://docs.guance.com/integrations/azure_sqlserver/)

## 将 Azure SQL 监控视图绑定到 MSSQL 链路详情

### 步骤说明

1. **确认调用目标。** 在销售页刷新列表，进入 **应用性能监测 → 链路**，打开这次请求，在火焰图或 Span 列表中选中数据库调用。核对 `service=ccg-aks-sales-api-mssql`、`db_system=mssql`，以及 `out_host=sql-chinachem-hk-poc-0959.database.windows.net`。记下这个数据库 Span 的服务名，稍后用于绑定。
2. **准备用户视图。** 在 **场景 → 内置视图 → 用户视图** 查找 **Azure SQL Servers 监控视图 · AKS properties**。本工作空间已有这个视图，直接打开即可。在新工作空间复现时，新建空白用户视图，进入编辑页，使用**导入视图 JSON** 导入[本次已验证的视图模板](manifests/azure-sql-inner-view.json)，以同名保存。附件来自 Azure SQL Servers 集成自带的监控仪表板，保留了 21 张图表。
3. **固定指标来源。** 打开其中一张图表的查询配置。指标集应为 `azure_sql_servers_databases`，每张图表同时按 `account_name=CCG_AKS_SQL_HK` 和数据库完整 `resource_id` 精确筛选。这两个条件已写入附件。迁移到客户环境时，从 **Azure Portal → SQL databases → 目标数据库 → JSON View** 复制 Resource ID，对照观测云指标上的 `resource_id` 实际值，在导入前统一替换 JSON 中的资源 ID 和账号别名。保留指标标签实际使用的大小写。
4. **绑定服务。** 在 **场景 → 内置视图 → 用户视图** 找到该视图，打开**绑定**。字段选 **service（链路服务）**，使用精确匹配（`in`），唯一值填 `ccg-aks-sales-api-mssql`，点击**确定**。这里的 `service` 决定在哪些 Span 上显示页签；上一步的云账号和资源 ID 决定图表读取哪一个数据库的指标。[官方绑定说明](https://docs.guance.com/scene/built-in-view/bind-view/)

### 预期结果与验收

重新打开实际请求，选中服务为 `ccg-aks-sales-api-mssql` 的数据库 Span，在**链路详情**点击 **Azure SQL Servers 监控视图 · AKS properties**。将时间范围设为包含该请求的 15 分钟，查看 CPU 使用率、会话数和已用数据空间，再到**指标**用相同资源 ID、时间范围和聚合核对其中一项。

本次在真实的 `SELECT 1 AS ok` 调用详情中看到了该页签。视图的 21 张图表中，18 张在验收窗口返回数据；差异备份、全量备份、日志备份 3 张在该窗口没有采样。若找不到页签，先核对当前选中的 Span 的 `service`；若页签出现但图表为空，先在指标集中检查该云账号和资源 ID 在相同时段是否有数据。

# 验证工作

## 从会话重放查看链路与日志

![图 4　从允许的公网出口实际访问 AKS 销售页。待数据加载后，点击页面刷新按钮触发同源 API。](Images_attachments/sales.png)

图 4　从允许的公网出口实际访问 AKS 销售页。待数据加载后，点击页面刷新按钮触发同源 API。

① 访问 `https://sales.example.com/sales.html`，等待 SDK 就绪后刷新列表。浏览器 Network 中检查 /api/documents 的 traceparent；RUM 与 replay 写入请求均应返回 200。只用测试文字检查输入框脱敏。

② 在用户访问监测选择新应用，打开刚才的会话和会话重放；在资源中选择 /api/documents，进入关联链路。异步 SDK 初始化前的首个请求可能没有 traceparent；优先选刷新操作。

③ 在链路瀑布图找到 ccg-aks-sales-api 与 ccg-aks-sales-api-mssql；在关联日志查看 http_request 和 db_query。以相同 trace_id 和对应 span_id 确认两条日志分别属于哪个调用。

| 项目 | 说明 |
| --- | --- |
| Session ID | cc4ab3ce-c559-456f-bb9b-78a46828dd63 |
| Trace ID | 729a327aa41af4d6098bf572f812a140 |
| Resource / result | GET /api/documents · HTTP 200 · 10 spans |
| http_request / span_id | 5553222709093226519 |
| db_query / span_id | 2770347966797788296 |

本次实测时间为 2026-11-30 香港时间 15:47 左右。历史样本需选相应时间范围；现场演示建议用新请求。原始核对结果见 evidence/browser.json 与 evidence/workspace.json。

## 核对主机、Pod 与容器日志

在「基础设施 → 主机」按 host 搜索；在「基础设施 → 容器 → Pod」按 pod_name 搜索。选择与链路相同时间段，查看 CPU、内存和就绪状态。日志查看器按 source=ccg-aks-sales-api 筛选。

| 项目 | 说明 |
| --- | --- |
| Host | aks-app-47998410-vmss000000 |
| Pod | properties-web-node-dddf86b46-ttg6m |
| Host CPU · usage_user | 2.97 % |
| Pod CPU / memory / ready | 1 mCPU / 54796288 B / 1 |
| stdout / stderr | aks_acceptance_stdout · info / aks_acceptance_stderr · error |

## 故障定位与回退

无重放：确认浏览器允许 CDN 和香港 RUM 域名，核对 app ID、Client Token 及 replay 写入状态。无链路：先确认 init container，再核对服务 9529、ddtrace 采集器和浏览器请求头。

无日志：确认采集镜像过滤匹配、web 注解及 containerd 挂载；等待一次容器发现周期后再发请求。有日志而未关联：比较原始 JSON 与解析后的 32 位十六进制 trace_id。无 Pod 指标：检查 AKS 节点访问、RBAC 和 aks.conf 的 Pod 开关。

```bash
kubectl -n datakit logs ds/datakit --tail=80
kubectl -n datakit logs deploy/datakit-operator --tail=80
kubectl -n ccg-test logs deploy/properties-web-node -c web --tail=15
```

回退应用：在 rollout history 核对接入前 revision 后，执行 kubectl -n ccg-test rollout undo deploy/properties-web-node --to-revision=N，并检查 rollout status 和销售页。更新 Secret 或 subPath 配置后需重建对应 Pod 以读取新值
