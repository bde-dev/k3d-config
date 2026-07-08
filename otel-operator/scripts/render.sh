#!/bin/bash
# Render every helm-templated install manifest for the otel-operator env from its
# committed *-values.yaml. These *-install.yaml outputs are gitignored (they churn on
# every render), so a fresh clone must run this before the manifests can be applied.
# create.sh calls this as step 0; you can also run it standalone after editing a values file.
# Requires the helm repos added by scripts/setup (open-telemetry, prometheus-community,
# grafana-community) and the mise-managed helm.
set -euo pipefail
eval "$(/usr/local/bin/mise activate bash)"
cd "$(dirname "$0")/.."            # -> otel-operator/

echo "rendering install manifests..."

# opentelemetry-operator (operator + CRDs)
helm template otel-operator open-telemetry/opentelemetry-operator \
  --namespace opentelemetry-operator-system --create-namespace \
  --values otel-operator/otel-operator-values.yaml \
  > otel-operator/otel-operator-install.yaml

# kube-prometheus-stack (Prometheus OTLP receiver + remote-write receiver + Grafana)
helm template kps prometheus-community/kube-prometheus-stack --version 86.1.0 \
  --namespace monitoring --create-namespace --include-crds \
  --values kube-prometheus-stack/kps-values.yaml \
  > kube-prometheus-stack/kps-install.yaml

# tempo (traces backend, monolithic + metrics-generator)
helm template tempo grafana-community/tempo --version 2.2.3 \
  --namespace monitoring \
  --values tempo/tempo-values.yaml \
  > tempo/tempo-install.yaml

# loki (logs backend, monolithic)
helm template loki grafana-community/loki --version 18.4.2 \
  --namespace monitoring \
  --values loki/loki-values.yaml \
  > loki/loki-install.yaml

echo "rendered: otel-operator, kube-prometheus-stack, tempo, loki"
