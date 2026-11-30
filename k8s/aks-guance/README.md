# AKS + Azure SQL observability release

This release targets an existing Linux/amd64 AKS deployment named `properties-web-node` with the container `web`, pod label `app=properties-web-node`, and a working Azure SQL connection in MSSQL mode. Its existing Service, ingress, firewall rules, SQL credentials and schema stay under the customer's management. Use the separate [self-managed Kubernetes guide](../guance/README.md) for the legacy environment.

## 1. Select the environment

From the merged checkout, sign in with Azure CLI and select the target subscription. Use an account allowed to run ACR builds, an AKS identity allowed to pull the resulting image, and a kubectl context with deployment access. The release uses Bash, Git, Python 3, kubectl and Azure CLI. Only the initial platform install requires cluster administration.

```bash
cd k8s/aks-guance
az account show --query '{subscription:name,id:id}' -o table
kubectl config get-contexts
export KUBE_CONTEXT='<customer AKS context>' AKS_NAME='<AKS cluster name>'
export APP_NAMESPACE='<existing application namespace>' ACR_NAME='<ACR name>'
export GUANCE_ENV='<environment label>' RUM_APPLICATION_ID='<Hong Kong Web RUM application ID>'
kubectl --context "$KUBE_CONTEXT" -n "$APP_NAMESPACE" get deploy properties-web-node
```

Create or select a dedicated Web application in Guance Hong Kong and enable Session Replay. The browser code uses asynchronous CDN loading, 100% RUM/replay/API tracing, same-origin API propagation and input masking. The service names are `ccg-aks-sales-web` and `ccg-aks-sales-api`.

## 2. Configure the platform once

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

The command builds the checked-out Git commit in ACR, pins the image by its build digest and rolls the existing application. It checks MSSQL health, a real application read, RUM configuration and ddtrace injection. Reuse the same environment settings for subsequent releases. Run one release at a time. The application patch expects an image-based deployment. Review existing source mounts or Beacon instrumentation before migrating a different deployment.

Open `/sales.html` through the existing customer URL and perform a document lookup. In Guance, open the session replay, follow its API request to the trace, and check the MSSQL span, host, Pod and logs. Match a log's `trace_id` with the trace. Open the bound SQL view and confirm data for the selected SQL resource. These checks require real browser traffic and workspace access.

If a release fails after the rollout starts, inspect the pods and return to the previous application revision if needed:

```bash
kubectl --context "$KUBE_CONTEXT" -n "$APP_NAMESPACE" rollout history deploy/properties-web-node
kubectl --context "$KUBE_CONTEXT" -n "$APP_NAMESPACE" rollout undo deploy/properties-web-node
kubectl --context "$KUBE_CONTEXT" -n "$APP_NAMESPACE" rollout status deploy/properties-web-node
```

[中文发布指南](README.zh-CN.md)
