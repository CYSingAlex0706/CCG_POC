#!/usr/bin/env bash
set -euo pipefail
case "${1:-}" in
  browser) ns=ccg-test; secret=aks-sales-browser; key=client-token; prompt="Browser Client Token" ;;
  dataway) ns=datakit; secret=aks-hk-dataway; key=url; prompt="Full Hong Kong DataWay write URL" ;;
  *) echo "Usage: bash set-secret.sh browser|dataway" >&2; exit 2 ;;
esac
read -rs -p "$prompt: " value
printf '\n' >&2
case "$1" in
  browser) [[ "$value" =~ ^[0-9a-fA-F]{32}$ ]] || { echo "Check Client Token format" >&2; exit 2; } ;;
  dataway) [[ "$value" =~ ^https://cn6-openway\.guance\.one/?\?token=.+$ ]] || { echo "Check Hong Kong DataWay URL and token" >&2; exit 2; } ;;
esac
printf '%s' "$value" | kubectl -n "$ns" create secret generic "$secret" \
  --from-file="$key=/dev/stdin" --dry-run=client -o yaml | kubectl apply -f -
