#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
registry=akschinachemhkpocregistry
repository=chinachem/properties-web
tag=${1:?Supply the tag you pushed to ACR}
digest=$(az acr repository show -n "$registry" --image "$repository:$tag" --query digest -o tsv)
[[ "$digest" =~ ^sha256:[0-9a-f]{64}$ ]]
patch=$(mktemp)
trap 'rm -f "$patch"' EXIT
sed "s|image: .*@sha256:.*|image: $registry.azurecr.io/$repository@$digest|" web-observed.patch.yaml > "$patch"
kubectl -n ccg-test patch deploy properties-web-node --type=strategic --patch-file "$patch"
kubectl -n ccg-test rollout status deploy/properties-web-node --timeout=5m
