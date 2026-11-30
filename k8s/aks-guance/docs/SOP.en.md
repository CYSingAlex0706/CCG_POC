# CCG high-fidelity demo · Guance integration

[English](SOP.en.md) · [简体中文](SOP.zh-CN.md)

**How to use this guide.** This illustrated SOP documents the validated demo and its manual configuration. For a new installation use the [AKS release guide](../README.md) for the current manifests, credentials and deployment command. Use the sections below for console setup and telemetry acceptance. Resource names and evidence are demo examples.


For engineers onboarding an existing AKS workload to Guance. This guide starts with the Chinachem property sales application and its working Azure SQL database.

# Preparation

## Version

The demo uses commit [`c047495`](https://github.com/CYSingAlex0706/CCG_POC/tree/c0474954a0f99882d0a468ec6557daedcfa76a25/NodeJS_MSSQL), which includes PR #2, the sales page, fault-injection controls and the application’s own telemetry. The browser sends that telemetry to same-origin `/api/rum`. The Guance SDK is added during integration.

| Item | Details |
| --- | --- |
| AKS / runtime | v1.36.5 · Ubuntu 24.04 · containerd · linux/amd64 |
| RUM / APM | CCG_AKS_SALES_HK · ccg-aks-sales-web · ccg-aks-sales-api |
| MSSQL / logs | ccg-aks-sales-api-mssql · source=ccg-aks-sales-api |
| Environment / version | aks-poc · c047495-aks1 |
| Cluster / workspace | aks-chinachem-hk-poc · chinachemgroup_poc |

The Hong Kong workspace is shared. Filter by app_id, service, env and cluster to isolate the AKS deployment. For another installation, agree on unique names and update the SDK, Operator, log annotation and Azure cloud integration settings together.

## Deployment architecture

The Node.js application runs on AKS behind an Azure public load balancer. It connects to Azure SQL Database.

![Architecture before integration](Images_attachments/image%201.png)

## Access the demo on Azure

Open the sales page at the customer application URL from an allowed public IP address. Use the hostname and access rules supplied by your Azure administrator.

![Sales page on Azure](Images_attachments/image.png)

### Connect to the cluster and record its revision

Clone the repository and open a shell inside the checkout. Use one Bash session. Install Azure CLI, kubectl and Git on the administration host. Use a Linux amd64 Docker builder or equivalent Buildx builder with ACR push access.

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

Select the intended subscription with `az account set --subscription <ID>` before fetching credentials. Record the current deployment revision for rollback. The demo sales page lists eight database records. Customer datasets will differ.

# Integration

## Target architecture

![Target architecture after integration](Images_attachments/flow-en.png)

[Edit in draw.io](Images_attachments/flow-en.drawio)

Follow the black solid arrows to trace a sales request from the browser through the public load balancer to the Node.js Pod and Azure SQL. Teal dashed arrows carry telemetry toward Guance Hong Kong. The grey dotted arrow marks the Operator injecting dd-trace when AKS creates a Pod.

| Telemetry | Path to the Hong Kong workspace |
| --- | --- |
| RUM and session replay | Browser RUM SDK → RUM OpenWay → workspace |
| API and MSSQL spans, stdout/stderr | Web Pod → in-cluster DataKit → DataWay → workspace |
| Node and Pod metrics | DataKit DaemonSet on AKS nodes → DataWay → workspace |
| Azure SQL platform metrics | Azure Monitor → Azure SQL Servers integration under Cloud Account Management → workspace |

## Integrate RUM and enable Session Replay

### Procedure

In the Hong Kong console, select chinachemgroup_poc and open Real User Monitoring → Applications. Select 华懋 AKS · 香港物业销售. In a fresh workspace, create a Web application, enter its name and unique application ID, save, and open integration settings.

Select **Manual access → Use public DataWay → Asynchronous CDN**. The browser sends RUM and replay directly to the Hong Kong intake. The following excerpts come from the AKS application in the Hong Kong console.

![Public DataWay intake and selected asynchronous CDN option](Images_attachments/rum-public-dataway.png)

Check the generated `applicationId` against `CCG_AKS_SALES_HK`. For a new integration, copy the `site` displayed for this application. The console currently shows `https://cn6-rum-openway.guance.com`; the deployed and verified demo uses `https://cn6-rum-openway.guance.one`.

![Application ID and site from the actual console](Images_attachments/rum-app-site.png)

Copy this Web application's **Client Token** and enter it at the hidden prompt.

```bash
cd "$KIT"
bash manifests/set-secret.sh browser
```

The console template shows **100% session sampling and 70% replay sampling**. In the deployed SDK configuration, set **both to 100%**, and set `defaultPrivacyLevel` to `mask-user-input`.

![Sampling fields in the console template](Images_attachments/rum-sampling.png)

| Item | Details |
| --- | --- |
| applicationId / service | CCG_AKS_SALES_HK / ccg-aks-sales-web |
| site | https://cn6-rum-openway.guance.one |
| sessionSampleRate / sessionReplaySampleRate | 100 / 100 |
| defaultPrivacyLevel | mask-user-input |
| tracingSampleRate / traceType | 100 / w3c_traceparent |
| allowedTracingUrls | window.location.origin + '/api/' |

The application patch `manifests/application-source.patch` adds the async CDN and local initialization to all four static HTML entry points and /legacy. The onReady callback initializes the SDK and calls startSessionReplayRecording(). Only same-origin /api/ calls receive the trace header. Requests made before SDK readiness can precede injection.

[Guance · Web SDK](https://docs.guance.com/real-user-monitoring/web/app-access/)

### Expected result

Privacy check: a synthetic value was typed in a temporary input. The decoded replay contained a masked input event and no copy of the plaintext value. See evidence/privacy.json.

After the application rollout, the browser should send data to both Hong Kong RUM and replay endpoints. Follow the Verification section to check the complete flow.

## Install DataKit on AKS

### Procedure

In the Hong Kong workspace, open Integrations → DataKit → Kubernetes / DaemonSet. Copy the complete DataWay write URL including its token query parameter. Create the Secret with the [credential setup script](manifests/set-secret.sh), then deploy the attached [datakit.yaml](manifests/datakit.yaml).

```bash
cd "$KIT"
kubectl create namespace datakit --dry-run=client -o yaml | kubectl apply -f -
bash manifests/set-secret.sh dataway
kubectl apply -f manifests/datakit.yaml
kubectl -n datakit rollout status ds/datakit --timeout=5m
kubectl -n datakit get ds,svc
```

![Figure 3. Two navigation entries from the Hong Kong console: Real User Monitoring for the browser application and Integrations for DataKit.](Images_attachments/console-nav.png)

Figure 3. Two navigation entries from the Hong Kong console: Real User Monitoring for the browser application and Integrations for DataKit.

#### Changes to the upstream manifest

| Item | Details |
| --- | --- |
| ENV_DEFAULT_ENABLED_INPUTS | Keep dk, cpu, mem, disk, diskio, net, system and hostobject. Add ddtrace and ebpf. Omit statsd, swap, host_processes and kubernetesprometheus. |
| datakit-conf / aks.conf | Enable container via an explicit file. Collect container, Kubernetes and Pod metrics every 60 s with node-local discovery. Mount /run/containerd at /var/run/containerd. |
| ENV_DATAWAY / tags | Read key url from aks-hk-dataway. Set cluster identity and election scope to aks-chinachem-hk-poc. |
| container_include_log | Match image:*chinachem/properties-web*. The web annotation selects the source, service and log parser for both container streams. |

### Expected result

Check that DESIRED, READY and AVAILABLE agree. This cluster reported 1/1. DataKit 1.94.6 receives data inside the cluster on port 9529.

[Guance · Kubernetes DaemonSet](https://docs.guance.com/datakit/datakit-daemonset-deploy/) · [Upstream manifest](https://static.guance.com/datakit/datakit.yaml)

## Install DataKit Operator

### Procedure

Deploy the attached [operator.yaml](manifests/operator.yaml). Compared with the upstream v1.10.1 configuration, this deployment enables only Node.js dd-trace injection and selects new Pods using the namespace and label below. The webhook uses `failurePolicy: Fail`, so wait for Operator readiness before rolling out the application.

```bash
cd "$KIT"
kubectl apply -f manifests/operator.yaml
kubectl -n datakit rollout status deploy/datakit-operator --timeout=5m
kubectl get mutatingwebhookconfiguration datakit-operator-mutation
kubectl -n datakit get endpointslices
```

| Item | Details |
| --- | --- |
| Operator / init image | v1.10.1 / dd-lib-js-init:5.102.0 |
| Namespace / Pod label | ccg-test / admission.datakit/ddtrace-language=nodejs |
| DD_SERVICE / DD_ENV | ccg-aks-sales-api / aks-poc |
| DD_TRACE_AGENT_URL | http://datakit-service.datakit.svc.cluster.local:9529 |
| DD_TRACE_SAMPLE_RATE / DD_TRACE_128_BIT_TRACEID_LOGGING_ENABLED | 1 / true |

#### How a log receives the same trace ID

Operator installs the tracer under /datadog-lib. The application uses that same dd-trace instance to call tracer.inject(context, "log", carrier) on the active span, then adds carrier.dd to its JSON record. The middleware captures the context before the response finishes so the finish callback retains both IDs.

The Downward API supplies Pod name, namespace and node name; DD_TAGS attaches them to spans. DataKit parses IDs, msg, level and ctx.path using ccg-aks-sales.p. The database instrumentation produces the MSSQL service name automatically.

[Guance · DataKit Operator](https://docs.guance.com/datakit/datakit-operator/) · [Upstream manifest](https://static.guance.com/datakit-operator/datakit-operator.yaml)

#### Roll out the instrumented application

To deploy the published image from the POC registry, run the [release script](manifests/deploy-web.sh) on the administration host:

```bash
cd "$KIT"
bash manifests/deploy-web.sh c047495-aks1
```

To build your own image, apply the [source patch](manifests/application-source.patch) and follow the [build and release instructions](manifests/build-image-en.md).

The [web Deployment patch](manifests/web-observed.patch.yaml) sets the injection label, log annotation, node and Pod variables, and browser token mount. For a different container or registry, update containers[].name, `datakit/<container>.logs`, the image filter and release script together.

### Expected result

The new Pod contains `datakit-lib-init`. After refreshing the sales list, find the API request under `ccg-aks-sales-api` and follow its calls to `ccg-aks-sales-api-mssql`.

## Monitor Azure SQL through Cloud Account Management

### Procedure

1. In the Hong Kong workspace `chinachemgroup_poc`, use an Owner or Administrator account and confirm hosted DataFlux Func is enabled.
2. In Azure Portal, open **Microsoft Entra ID → App registrations**. Obtain the application (client) ID, directory (tenant) ID and a client secret **value**. In **Subscriptions → target subscription → Access control (IAM)**, record the subscription ID. For this POC grant the application **Monitoring Reader** under **Resource groups → aks-chinachem-hk-poc → Access control (IAM)**.
3. In Guance, open **Integrations → Cloud Account Management → New cloud account → Azure**. Select the international cloud for East Asia, enter the tenant ID, client ID, secret value and an account alias. Test the connection, then save.
4. Once the saved account shows **Available**, open its **Integrations** tab. Find **Azure SQL Servers**, click **Install**, and confirm the selected cloud account is `CCG_AKS_SQL_HK`. Keep CPU, physical data read, log write, sessions and storage metrics selected. Set the interval to **1 minute** and click **Install cloud collector**.
5. Confirm that **Azure SQL Servers** appears under **Installed**. In **Metrics**, open `azure_sql_servers_databases`, filter by `account_name=CCG_AKS_SQL_HK` and `resource_name=properties`, and verify that the full `resource_id` identifies the expected server and database.

### Expected result

New samples for the selected database appear under fields such as `cpu_percent_average`, `physical_data_read_percent_average` and `log_write_percent_average`. Compare a sample with Azure Monitor for the same resource, time and aggregation. The APM service `ccg-aks-sales-api-mssql` continues to identify calls made by the Node.js application. The cloud collector runs every minute. In Metrics, select `azure_sql_servers_databases` and filter on `account_name=CCG_AKS_SQL_HK` and `resource_name=properties`. All three metrics matched Azure Monitor for 2026-11-30 16:58 Hong Kong time. The legacy AKS collection job is suspended. [Acceptance record](evidence/azure-sql-cloud.json)

[Guance Azure authorization](https://docs.guance.com/cloud-account/azure/) · [Azure SQL Servers integration](https://docs.guance.com/integrations/azure_sqlserver/)

## Bind the Azure SQL monitoring view to MSSQL span details

### Procedure

1. **Identify the database call.** Refresh the sales list, open the request in **APM → Traces**, and select its database span in the flame graph or span list. Verify `service=ccg-aks-sales-api-mssql`, `db_system=mssql`, and `out_host=sql-chinachem-hk-poc-0959.database.windows.net`. Use this span’s service name for the binding.
2. **Prepare the user view.** Under **Scenes → Built-in Views → User Views**, open **Azure SQL Servers 监控视图 · AKS properties**. This view already exists in the POC workspace. To reproduce it in a new workspace, create a blank user view, open its editor, choose **Import View JSON**, import the [verified view template](manifests/azure-sql-inner-view.json), and save it under the same name. The template retains the 21 charts from the Azure SQL Servers integration dashboard.
3. **Scope the charts to the database.** Inspect a chart query. Every chart uses the `azure_sql_servers_databases` measurement and two exact filters together: `account_name=CCG_AKS_SQL_HK` and the database’s full `resource_id`. Both are set in the attachment. For another deployment, copy the resource ID from **Azure Portal → SQL databases → target database → JSON View** and compare it with the actual metric tag in Guance. Before import, replace all occurrences of the POC resource ID and account alias in the JSON, matching the case used by the metric tags.
4. **Bind the service.** In **Scenes → Built-in Views → User Views**, open **Bind** for this view. Select the **service** field, choose exact matching (`in`), enter `ccg-aks-sales-api-mssql` as the sole value, and confirm. The service selects which spans display the tab. The cloud account and resource ID select the database whose metrics the charts display. [Guance binding reference](https://docs.guance.com/scene/built-in-view/bind-view/)

### Expected result and verification

Reopen the request and select the `ccg-aks-sales-api-mssql` database span. In **Trace Details**, open **Azure SQL Servers 监控视图 · AKS properties**. Choose a 15-minute window containing the request. Inspect CPU utilization, session count and used storage, then cross-check one chart in **Metrics** with the same resource ID, time window and aggregation.

The tab appeared on a real `SELECT 1 AS ok` span. Of the 21 chart queries, 18 returned data in the verification window. Differential, full and log backup charts had no samples in that interval. If the tab is missing, check the selected span’s service. If the tab opens with empty charts, check for metric samples for that account and resource ID in the same interval.

# Verification

## Follow a replay session to its trace and logs

![Figure 4. Actual AKS sales page opened from an allowed public IP. After the data loads, use its refresh button to issue another same-origin API call.](Images_attachments/sales.png)

Figure 4. Actual AKS sales page opened from an allowed public IP. After the data loads, use its refresh button to issue another same-origin API call.

① Open `https://sales.example.com/sales.html`, wait for SDK readiness and refresh the list. Inspect traceparent on /api/documents in Network. The RUM and replay intake requests should return 200. Use synthetic text to check input masking.

② Open the new RUM application, select the recent session and its replay, then choose /api/documents in Resources and open its linked trace. Use the refresh action: the first request can precede asynchronous SDK initialization.

③ Find ccg-aks-sales-api and ccg-aks-sales-api-mssql in the waterfall. In related logs, locate http_request and db_query. Match their trace_id and individual span_id values to the calls in the trace.

| Item | Details |
| --- | --- |
| Session ID | cc4ab3ce-c559-456f-bb9b-78a46828dd63 |
| Trace ID | 729a327aa41af4d6098bf572f812a140 |
| Resource / result | GET /api/documents · HTTP 200 · 10 spans |
| http_request / span_id | 5553222709093226519 |
| db_query / span_id | 2770347966797788296 |

This sample was captured around 15:47 Hong Kong time on 30 Nov 2026. Select that historical window to find the sample, or generate a fresh request for a live demonstration. See evidence/browser.json and evidence/workspace.json.

## Verify host metrics, Pod metrics and container logs

In Infrastructure → Hosts, filter by host. In Infrastructure → Containers → Pods, filter by pod_name. Use the trace time window to inspect CPU, memory and readiness. In Logs, filter source=ccg-aks-sales-api.

| Item | Details |
| --- | --- |
| Host | aks-app-47998410-vmss000000 |
| Pod | properties-web-node-dddf86b46-ttg6m |
| Host CPU · usage_user | 2.97 % |
| Pod CPU / memory / ready | 1 mCPU / 54796288 B / 1 |
| stdout / stderr | aks_acceptance_stdout · info / aks_acceptance_stderr · error |

## Troubleshooting and rollback

Missing replay: check access to the CDN and Hong Kong RUM endpoint, the app ID, browser token and replay intake status. Missing traces: inspect the init container, DataKit service on port 9529, ddtrace input and browser request header.

Missing logs: check the image filter, web annotation and containerd mount, then issue a fresh request after a discovery interval. If logs are present but unlinked, compare the 32-character hexadecimal trace_id in raw and parsed records. For missing Pod metrics check node access, RBAC and the Pod switch in aks.conf.

```bash
kubectl -n datakit logs ds/datakit --tail=80
kubectl -n datakit logs deploy/datakit-operator --tail=80
kubectl -n ccg-test logs deploy/properties-web-node -c web --tail=15
```

To roll back, confirm the pre-integration revision in rollout history, run kubectl -n ccg-test rollout undo deploy/properties-web-node --to-revision=N and verify rollout status and the sales page. Recreate the relevant Pods after updating Secrets or subPath-mounted configuration.
