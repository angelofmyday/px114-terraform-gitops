#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 2 || ! $1 =~ ^[0-9a-f]{40}$ || ! $2 =~ ^sha256:[0-9a-f]{64}$ ]]; then
  echo "Usage: $0 <commit-sha-tag> <sha256:digest>" >&2
  exit 2
fi

tag=$1
digest=$2
namespace=main-product-line
app=investment-app
image="270908226594.dkr.ecr.us-east-2.amazonaws.com/investment-app:$tag"
deployment_image=''

for ((attempt = 1; attempt <= 60; attempt++)); do
  deployment_image=$(kubectl -n "$namespace" get deployment "$app" --ignore-not-found \
    --request-timeout=10s -o jsonpath='{.spec.template.spec.containers[0].image}')
  if [[ "$deployment_image" == "$image" ]]; then
    break
  fi
  sleep 5
done

if [[ "$deployment_image" != "$image" ]]; then
  printf 'Expected %s, deployment references %s\n' "$image" "$deployment_image" >&2
  exit 1
fi

kubectl -n "$namespace" rollout status "deployment/$app" --timeout=5m

replicas=$(kubectl -n "$namespace" get deployment "$app" \
  --request-timeout=10s -o jsonpath='{.spec.replicas}')
pod_list=$(kubectl -n "$namespace" get pods --request-timeout=10s \
  -l "app.kubernetes.io/instance=$app" -o json)

if ! jq -e --arg app "$app" --arg image "$image" --arg digest "$digest" \
  --argjson replicas "$replicas" '
    [.items[] | select(.metadata.deletionTimestamp == null)] as $pods
    | ($replicas > 0) and (($pods | length) == $replicas)
      and all($pods[];
        any(.status.conditions[]?; .type == "Ready" and .status == "True")
        and any(.spec.containers[]; .name == $app and .image == $image)
        and any(.status.containerStatuses[]?;
          .name == $app and .ready and (.imageID | endswith($digest))))
  ' <<< "$pod_list" >/dev/null; then
  echo "Expected image digest is not running in all ready replicas: $digest" >&2
  exit 1
fi
printf 'Verified %s ready replicas running %s (%s)\n' "$replicas" "$image" "$digest"

page=$(kubectl get --request-timeout=30s \
  --raw "/api/v1/namespaces/$namespace/services/$app:80/proxy/")
if ! grep -Eq '<tr><td>(Buy|Sell)</td><td>\$[0-9]+\.[0-9]{2}</td><td><time datetime="[^"]+">' \
  <<< "$page"; then
  echo 'Recent trades: the application returned no trade row' >&2
  exit 1
fi
echo 'Recent trades: verified a trade row returned by the application'
