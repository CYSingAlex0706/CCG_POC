# AKS + Azure SQL observability release

[Illustrated integration SOP](docs/SOP.en.md) · [中文版图文 SOP](docs/SOP.zh-CN.md)


The AKS image is built from the standalone `app/` directory. Its business code and dependency lockfile come from clean release `c047495`. The additions are browser RUM and ddtrace log correlation. DataKit and its admission operator are installed at cluster level. The image connects to an existing, initialized Azure SQL database. Select a Linux/amd64 node pool.

## 1. Select the environment

From the merged checkout, sign in with Azure CLI and select the target subscription. Use an account allowed to run ACR builds, an AKS identity allowed to pull the resulting image, and a kubectl context with deployment access. The release uses Bash, Git, Python 3, kubectl and Azure CLI. Only the initial platform install requires cluster administration.

```bash
cd k8s/aks-guance
az account show --query '{subscription:name,id:id}' -o table
kubectl config get-contexts
export KUBE_CONTEXT='<customer AKS context>' AKS_NAME='<AKS cluster name>'
export APP_NAMESPACE='<application namespace>' ACR_NAME='<ACR name>'
export GUANCE_ENV='<environment label>' RUM_APPLICATION_ID='<Hong Kong Web RUM application ID>'
kubectl --context "$KUBE_CONTEXT" create namespace "$APP_NAMESPACE" --dry-run=client -o yaml | kubectl --context "$KUBE_CONTEXT" apply -f -
```

Create or select a dedicated Web application in Guance Hong Kong and enable Session Replay. The browser code uses asynchronous CDN loading, 100% RUM/replay/API tracing, same-origin API propagation and input masking. The service names are `ccg-aks-sales-web` and `ccg-aks-sales-api`.

## 2. Configure the platform once

For a fresh namespace, provision `aks-sales-sql` from your secret manager, or load a protected local env file containing `DB_HOST`, `DB_NAME`, `DB_USER` and `DB_PASSWORD` (one key=value per line). Use the Azure SQL DNS name and an application account that can read the sales data. Confirm AKS can reach SQL over TCP 1433.

```bash
kubectl --context "$KUBE_CONTEXT" -n "$APP_NAMESPACE" create secret generic aks-sales-sql --from-env-file=/secure/azure-sql.env
```

In Bash, create the browser Secret using the application's public Client Token. The DataWay URL belongs only in the collector namespace.

```bash
read -rsp 'Browser Client Token: ' token; echo
printf %s "$token" | kubectl --context "$KUBE_CONTEXT" -n "$APP_NAMESPACE" create secret generic aks-sales-browser --from-file=client-token=/dev/stdin
unset token
```

On a cluster without DataKit and DataKit Operator, install the supplied versions. The manifests include privileged node collection and a webhook scoped to the application. Generate them again when changing cluster, namespace or environment.

```bash
kubectl --context "$KUBE_CONTEXT" create namespace datakit --dry-run=client -o yaml | kubectl --context "$KUBE_CONTEXT" apply -f -
read -rsp 'Full Hong Kong DataWay write URL: ' dataway; echo
printf %s "$dataway" | kubectl --context "$KUBE_CONTEXT" -n datakit create secret generic guance-dataway --from-file=url=/dev/stdin
unset dataway
./release.sh platform-manifests > /tmp/ccg-platform.yaml
kubectl --context "$KUBE_CONTEXT" apply -f /tmp/ccg-platform.yaml
```

For a shared installation, have the cluster owner merge the application's ddtrace injection rule and selectors, container log filter and parser into the existing configuration. Keep the platform owner's TLS, RBAC and existing collector rules. Verify the operator and DataKit rollouts. After changing the operator's ConfigMap environment source, restart the operator before releasing application pods.

Azure SQL metrics come from Guance **Cloud Account Management → Microsoft Azure**. Select the customer's SQL resources in the Hong Kong workspace and confirm that metrics arrive. Bind the Azure SQL Servers built-in view to the APM service `ccg-aks-sales-api-mssql` and scope its dashboard variables to the customer's SQL resource. This is a one-time workspace setting.

## 3. Release a merged revision

```bash
./release.sh deploy
```

This builds the standalone app in ACR and deploys the returned digest. A fresh namespace receives a web Deployment and a ClusterIP Service on port 80. Route the customer ingress to that Service, or preview with the command below. On an existing clean `properties-web-node` Deployment with container `web` and the matching pod label, the release reuses its SQL settings and Service. The script checks MSSQL health, an application read, RUM settings and ddtrace injection.

```bash
kubectl --context "$KUBE_CONTEXT" -n "$APP_NAMESPACE" port-forward svc/properties-web-node 18081:80
# Open http://127.0.0.1:18081/sales.html on the same computer
```

To release the same image to multiple environments, build it once on the build host with `ACR_NAME` set. Deliver the printed image reference to the release operator.

```bash
./release.sh build-image
# On the release host, after setting its environment:
export RELEASE_IMAGE='<ACR login server>/chinachem/properties-web@sha256:<build digest>'
./release.sh deploy
```

Open `/sales.html` through the existing customer URL and perform a document lookup. In Guance, open the session replay, follow its API request to the trace, and check the MSSQL span, host, Pod and logs. Match a log's `trace_id` with the trace. Open the bound SQL view and confirm data for the selected SQL resource. These checks require real browser traffic and workspace access.

If a release fails after the rollout starts, inspect the pods and return to the previous application revision if needed:

```bash
kubectl --context "$KUBE_CONTEXT" -n "$APP_NAMESPACE" rollout history deploy/properties-web-node
kubectl --context "$KUBE_CONTEXT" -n "$APP_NAMESPACE" rollout undo deploy/properties-web-node
kubectl --context "$KUBE_CONTEXT" -n "$APP_NAMESPACE" rollout status deploy/properties-web-node
```

[中文发布指南](README.zh-CN.md)
