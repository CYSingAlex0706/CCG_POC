#!/usr/bin/env bash
# Run from a checkout of the merged release. Azure CLI and kubectl must be signed in.
set -euo pipefail
cd "$(dirname "$0")"
: "${KUBE_CONTEXT:?Set KUBE_CONTEXT}" "${APP_NAMESPACE:?Set APP_NAMESPACE}" "${GUANCE_ENV:?Set GUANCE_ENV}"
label='^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$'
[[ $APP_NAMESPACE =~ $label && $GUANCE_ENV =~ $label ]] || { echo "Invalid namespace or environment"; exit 2; }
k=(kubectl --context "$KUBE_CONTEXT")
app=("${k[@]}" -n "$APP_NAMESPACE")
platform=("${k[@]}" -n datakit)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

case "${1:-}" in
platform-manifests)
  : "${AKS_NAME:?Set AKS_NAME}"
  [[ $AKS_NAME =~ $label ]] || { echo "Invalid cluster label"; exit 2; }
  sed -e "s/CLUSTER_VALUE/$AKS_NAME/g" -e "s/NAMESPACE_VALUE/$APP_NAMESPACE/g" \
      -e "s/ENV_VALUE/$GUANCE_ENV/g" datakit.yaml operator.yaml
  ;;
deploy)
  : "${ACR_NAME:?Set ACR_NAME}" "${RUM_APPLICATION_ID:?Set RUM_APPLICATION_ID}"
  [[ $RUM_APPLICATION_ID =~ ^[A-Za-z0-9_-]+$ ]] || { echo "Invalid RUM application ID"; exit 2; }
  "${platform[@]}" rollout status ds/datakit --timeout=2m
  "${platform[@]}" rollout status deploy/datakit-operator --timeout=2m
  "${app[@]}" get secret aks-sales-browser -o name >/dev/null
  "${app[@]}" get deploy properties-web-node -o json > "$tmp/current.json"
  python3 - "$tmp/current.json" <<'PY'
import json, sys
spec = json.load(open(sys.argv[1]))["spec"]["template"]["spec"]
web = next(c for c in spec["containers"] if c["name"] == "web")
if spec.get("nodeSelector", {}).get("kubernetes.io/arch", "amd64") != "amd64":
    sys.exit("This build targets linux/amd64. Review the AKS node architecture.")
if any(m["mountPath"].startswith(("/app/src", "/app/public/")) and
       m["mountPath"] != "/app/public/guance-client-token" for m in web.get("volumeMounts", [])):
    sys.exit("Existing source mounts mask the release image. Review this deployment before proceeding.")
if any("beacon" in c["name"] for c in spec.get("initContainers", [])):
    sys.exit("Remove the previous Beacon integration from this AKS workload first.")
PY
  "${app[@]}" exec deploy/properties-web-node -c web -- node -e '
    fetch("http://127.0.0.1:" + (process.env.PORT || 8080) + "/api/health").then(r => r.json()).then(h => {
      if (h.data_mode !== "mssql" || h.status !== "ok") process.exitCode = 1;
    }).catch(() => { process.exitCode = 1; });'
  sha=$(git rev-parse HEAD)
  mkdir "$tmp/source"
  git archive "$sha:NodeJS_MSSQL" | tar -x -C "$tmp/source"
  repo=chinachem/properties-web
  # Use the digest from this build's own run, even if another operator builds the same commit.
  digest=$(az acr build -r "$ACR_NAME" -t "$repo:$sha" --platform linux/amd64 \
    --no-logs --query 'outputImages[0].digest' -o tsv "$tmp/source")
  [[ $digest =~ ^sha256:[a-f0-9]{64}$ ]]
  registry=$(az acr show -n "$ACR_NAME" --query loginServer -o tsv)
  image="$registry/$repo@$digest"
  sed -e "s|IMAGE_VALUE|$image|" -e "s/VERSION_VALUE/$sha/g" -e "s/ENV_VALUE/$GUANCE_ENV/g" \
      -e "s/APPID_VALUE/$RUM_APPLICATION_ID/g" web.patch.yaml > "$tmp/web.yaml"
  "${app[@]}" patch deploy properties-web-node --type=strategic --patch-file "$tmp/web.yaml"
  "${app[@]}" rollout status deploy/properties-web-node --timeout=10m
  "${app[@]}" exec deploy/properties-web-node -c web -- node -e '
    (async () => {
      const get = path => fetch("http://127.0.0.1:" + (process.env.PORT || 8080) + path);
      const health = await (await get("/api/health")).json();
      if (health.status !== "ok" || health.data_mode !== "mssql") throw Error("Azure SQL health check failed");
      const docs = await get("/api/documents");
      if (!docs.ok) throw Error("Read from application database failed");
      const cfg = await (await get("/guance-rum-config")).json();
      if (cfg.applicationId !== process.env.RUM_APPLICATION_ID) throw Error("Unexpected RUM application");
      if (!/^[a-f0-9]{32}$/i.test((await (await get("/guance-client-token")).text()).trim())) throw Error("Invalid browser token");
      require.resolve(process.env.APM_LOG_TRACER_MODULE);
      if (process.env.DD_SERVICE !== "ccg-aks-sales-api") throw Error("Missing ddtrace injection");
      console.log("Azure SQL, RUM configuration and ddtrace injection verified");
    })().catch(e => { console.error(e.message); process.exitCode = 1; });'
  ;;
*) echo "Usage: release.sh platform-manifests | deploy" >&2; exit 2 ;;
esac
