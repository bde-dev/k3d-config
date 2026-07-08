#!/bin/bash
# Reproducibly (re)create the otel-operator k3d environment:
#   persistent local registry -> build+push app image -> create cluster (auto-applies
#   all operator / kube-prometheus-stack / dotnet-app manifests) -> re-admit the app
#   pod so the OTel operator webhook instruments it.
set -euo pipefail
eval "$(/usr/local/bin/mise activate bash)"
cd "$(dirname "$0")/.."            # -> otel-operator/

REG_NAME=registry.localhost
REG_PORT=5000
IMG="k3d-${REG_NAME}:${REG_PORT}/dotnet-app:0.1.0"
CTX=k3d-otel-operator

# 0. render the install manifests (gitignored) from their values so the files: sources exist
"$(dirname "$0")/render.sh"

# 1. persistent local registry (survives cluster recreate; idempotent)
k3d registry list 2>/dev/null | grep -q "k3d-${REG_NAME}" \
  || k3d registry create "${REG_NAME}" --port "${REG_PORT}"

# 2. build + push the app image to the registry
docker build -t "${IMG}" ./dotnet-app
docker push "${IMG}"

# 3. create the cluster (registries.use wires the pull; files: apply all manifests)
k3d cluster create -c ./otel-operator.yaml

# 4. beat the operator inject-webhook race (mpod.kb.io = Ignore): re-admit the app pod
# k3s applies the bundled manifests asynchronously after cluster-create returns, so the
# operator Deployment (and CRDs) may not exist yet — wait for it before waiting on rollout.
until kubectl --context "${CTX}" -n opentelemetry-operator-system get deploy/otel-operator-opentelemetry-operator >/dev/null 2>&1; do sleep 2; done
kubectl --context "${CTX}" -n opentelemetry-operator-system rollout status deploy/otel-operator-opentelemetry-operator --timeout=120s
# the Instrumentation CR can lose the apply race vs the operator's CRD; (re)apply it once the
# CRD exists, or the inject webhook has nothing to inject and the app emits no traces.
until kubectl --context "${CTX}" get crd instrumentations.opentelemetry.io >/dev/null 2>&1; do sleep 2; done
kubectl --context "${CTX}" -n default apply -f ./dotnet-app/kubernetes/instrumentation.yaml
kubectl --context "${CTX}" -n default rollout restart deploy/dotnet-app
kubectl --context "${CTX}" -n default rollout status deploy/dotnet-app --timeout=120s

echo
echo "otel-operator cluster ready:"
echo "  app:     http://localhost:4005/weatherforecast"
echo "  grafana: http://localhost:4005/  (admin / prom-operator)"
