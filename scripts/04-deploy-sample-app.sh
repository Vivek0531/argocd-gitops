#!/usr/bin/env bash
# =============================================================================
# Script 04 — Deploy sample-app via ArgoCD (GitOps flow)
# =============================================================================
set -euo pipefail

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; NC='\033[0m'
info()  { echo -e "${GREEN}[INFO]${NC}  $*"; }
warn()  { echo -e "${YELLOW}[WARN]${NC}  $*"; }
error() { echo -e "${RED}[ERROR]${NC} $*"; exit 1; }

APPS_NS="apps"

# ---------------------------------------------------------------------------
# 1. Create apps namespace
# ---------------------------------------------------------------------------
create_app_namespace() {
  info "Creating namespace: ${APPS_NS}"
  kubectl apply -f - <<EOF
apiVersion: v1
kind: Namespace
metadata:
  name: ${APPS_NS}
  labels:
    monitored: "true"
EOF
}

# ---------------------------------------------------------------------------
# 2. Register ArgoCD Application (GitOps — ArgoCD manages the app from Git)
# ---------------------------------------------------------------------------
register_argocd_app() {
  info "Applying ArgoCD Application manifest for sample-app..."
  kubectl apply -f "$(dirname "$0")/../apps/sample-app.yaml"
  info "ArgoCD Application registered."
}

# ---------------------------------------------------------------------------
# 3. Trigger manual sync (ArgoCD auto-syncs, but this forces immediate sync)
# ---------------------------------------------------------------------------
sync_app() {
  info "Syncing sample-app via ArgoCD..."
  kubectl port-forward svc/argocd-server -n argocd 8080:443 &>/dev/null &
  PF_PID=$!
  sleep 4

  PASSWORD=$(kubectl -n argocd get secret argocd-initial-admin-secret \
    -o jsonpath="{.data.password}" 2>/dev/null | base64 --decode || cat /tmp/argocd-password.txt)

  argocd login localhost:8080 \
    --username admin \
    --password "${PASSWORD}" \
    --insecure &>/dev/null 2>&1 || \
  argocd login localhost:8080 \
    --username admin \
    --password "Admin@gitops123" \
    --insecure

  argocd app sync sample-app --insecure || warn "Sync failed — app may not exist yet"
  argocd app wait sample-app --health --sync --timeout 120 --insecure || \
    warn "App not yet healthy — check ArgoCD UI"

  kill "${PF_PID}" 2>/dev/null || true
}

# ---------------------------------------------------------------------------
# 4. Apply ServiceMonitor for Prometheus scraping
# ---------------------------------------------------------------------------
apply_service_monitor() {
  info "Applying ServiceMonitor for sample-app metrics..."
  kubectl apply -f "$(dirname "$0")/../manifests/sample-app/servicemonitor.yaml"
}

# ---------------------------------------------------------------------------
# 5. Verify deployment
# ---------------------------------------------------------------------------
verify_deployment() {
  info "Checking deployment status..."
  kubectl rollout status deploy/sample-app -n "${APPS_NS}" --timeout=180s || \
    warn "Deployment not yet rolled out — check 'kubectl describe pod -n apps'"

  echo ""
  kubectl get pods,svc,hpa -n "${APPS_NS}"
  echo ""
  MINIKUBE_IP=$(minikube ip 2>/dev/null || echo "127.0.0.1")
  info "Sample app NodePort: http://${MINIKUBE_IP}:30080"
  info "Or use: kubectl port-forward svc/sample-app -n apps 8888:80"
  info "Then:   curl http://localhost:8888/healthz"
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
main() {
  info "=== Sample App Deployment via GitOps ==="
  create_app_namespace
  register_argocd_app
  sync_app
  apply_service_monitor
  verify_deployment

  echo ""
  info "Done. To simulate a GitOps update:"
  info "  1. Edit manifests/sample-app/deployment.yaml (e.g., change image tag)"
  info "  2. git commit -am 'bump image tag' && git push"
  info "  3. Watch ArgoCD auto-sync within ~3 minutes"
  info "  4. Observe metrics update in Grafana"
}

main "$@"
