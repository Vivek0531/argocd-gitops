#!/usr/bin/env bash
# =============================================================================
# Script 03 — Install Prometheus + Grafana via Helm (kube-prometheus-stack)
# =============================================================================
set -euo pipefail

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; NC='\033[0m'
info()  { echo -e "${GREEN}[INFO]${NC}  $*"; }
warn()  { echo -e "${YELLOW}[WARN]${NC}  $*"; }
error() { echo -e "${RED}[ERROR]${NC} $*"; exit 1; }

MONITORING_NS="monitoring"
CHART_VERSION="65.3.1"   # kube-prometheus-stack

# ---------------------------------------------------------------------------
# 1. Namespace + CRD pre-install
# ---------------------------------------------------------------------------
setup_namespace() {
  info "Creating namespace: ${MONITORING_NS}"
  kubectl apply -f - <<EOF
apiVersion: v1
kind: Namespace
metadata:
  name: ${MONITORING_NS}
  labels:
    monitoring: enabled
EOF
}

# ---------------------------------------------------------------------------
# 2. Install kube-prometheus-stack (Prometheus + Grafana + Alertmanager)
# ---------------------------------------------------------------------------
install_monitoring_stack() {
  if helm status kube-prometheus-stack -n "${MONITORING_NS}" &>/dev/null; then
    info "kube-prometheus-stack already installed — upgrading..."
    HELM_CMD="upgrade"
  else
    info "Installing kube-prometheus-stack..."
    HELM_CMD="install"
  fi

  # CRDs can be large — increase timeout
  helm "${HELM_CMD}" kube-prometheus-stack prometheus-community/kube-prometheus-stack \
    --namespace   "${MONITORING_NS}" \
    --version     "${CHART_VERSION}" \
    --values      "$(dirname "$0")/../helm/prometheus-values.yaml" \
    --set         grafana.adminPassword=grafana123 \
    --wait \
    --timeout 15m

  info "kube-prometheus-stack deployed."
}

# ---------------------------------------------------------------------------
# 3. Wait for all pods
# ---------------------------------------------------------------------------
wait_for_monitoring() {
  info "Waiting for Prometheus pods..."
  kubectl rollout status deploy/kube-prometheus-stack-grafana       \
    -n "${MONITORING_NS}" --timeout=300s
  kubectl rollout status deploy/kube-prometheus-stack-kube-state-metrics \
    -n "${MONITORING_NS}" --timeout=300s

  info "Waiting for StatefulSets..."
  kubectl rollout status statefulset/prometheus-kube-prometheus-stack-prometheus \
    -n "${MONITORING_NS}" --timeout=300s || \
    warn "Prometheus StatefulSet not yet ready — it may still be coming up"

  kubectl get pods -n "${MONITORING_NS}"
}

# ---------------------------------------------------------------------------
# 4. Apply custom ServiceMonitor for sample-app
# ---------------------------------------------------------------------------
apply_service_monitors() {
  info "Applying ServiceMonitor for sample-app..."
  kubectl apply -f "$(dirname "$0")/../manifests/sample-app/servicemonitor.yaml" || \
    warn "ServiceMonitor not applied — deploy sample-app first (script 04)"
}

# ---------------------------------------------------------------------------
# 5. Import Grafana dashboards via ConfigMap
# ---------------------------------------------------------------------------
apply_dashboards() {
  info "Applying Grafana dashboard ConfigMaps..."
  kubectl apply -f "$(dirname "$0")/../manifests/grafana/" -n "${MONITORING_NS}" || \
    warn "Grafana dashboard ConfigMaps not found — creating defaults."
}

# ---------------------------------------------------------------------------
# 6. Print access info
# ---------------------------------------------------------------------------
print_access_info() {
  echo ""
  echo "============================================"
  echo "  Monitoring Stack Ready"
  echo "============================================"
  echo "  Grafana:"
  echo "    kubectl port-forward svc/kube-prometheus-stack-grafana \\"
  echo "      -n monitoring 3000:80"
  echo "    URL:  http://localhost:3000"
  echo "    User: admin / grafana123"
  echo ""
  echo "  Prometheus:"
  echo "    kubectl port-forward svc/prometheus-kube-prometheus-stack-prometheus \\"
  echo "      -n monitoring 9090:9090"
  echo "    URL:  http://localhost:9090"
  echo ""
  echo "  Alertmanager:"
  echo "    kubectl port-forward svc/alertmanager-kube-prometheus-stack-alertmanager \\"
  echo "      -n monitoring 9093:9093"
  echo "    URL:  http://localhost:9093"
  echo "============================================"
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
main() {
  info "=== Monitoring Stack Installation ==="
  setup_namespace
  install_monitoring_stack
  wait_for_monitoring
  apply_service_monitors
  apply_dashboards
  print_access_info

  info "Run script 04 next to deploy the sample application."
}

main "$@"
