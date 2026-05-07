#!/usr/bin/env bash
# =============================================================================
# Script 02 — Install and configure ArgoCD
# =============================================================================
set -euo pipefail

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; NC='\033[0m'
info()  { echo -e "${GREEN}[INFO]${NC}  $*"; }
warn()  { echo -e "${YELLOW}[WARN]${NC}  $*"; }
error() { echo -e "${RED}[ERROR]${NC} $*"; exit 1; }

ARGOCD_NAMESPACE="argocd"
ARGOCD_VERSION="7.7.3"   # pin to a known-good chart version

# ---------------------------------------------------------------------------
# 1. Create namespace
# ---------------------------------------------------------------------------
create_namespace() {
  info "Creating namespace: ${ARGOCD_NAMESPACE}"
  kubectl apply -f - <<EOF
apiVersion: v1
kind: Namespace
metadata:
  name: ${ARGOCD_NAMESPACE}
  labels:
    app.kubernetes.io/managed-by: helm
EOF
}

# ---------------------------------------------------------------------------
# 2. Install ArgoCD via Helm
# ---------------------------------------------------------------------------
install_argocd() {
  if helm status argocd -n "${ARGOCD_NAMESPACE}" &>/dev/null; then
    info "ArgoCD already installed — upgrading..."
    HELM_CMD="upgrade"
  else
    info "Installing ArgoCD via Helm..."
    HELM_CMD="install"
  fi

  helm "${HELM_CMD}" argocd argo/argo-cd \
    --namespace "${ARGOCD_NAMESPACE}" \
    --version   "${ARGOCD_VERSION}"   \
    --values    "$(dirname "$0")/../helm/argocd-values.yaml" \
    --wait \
    --timeout 10m

  info "ArgoCD deployed."
}

# ---------------------------------------------------------------------------
# 3. Wait for ArgoCD pods
# ---------------------------------------------------------------------------
wait_for_argocd() {
  info "Waiting for ArgoCD pods to be ready..."
  kubectl rollout status deploy/argocd-server       -n "${ARGOCD_NAMESPACE}" --timeout=300s
  kubectl rollout status deploy/argocd-repo-server  -n "${ARGOCD_NAMESPACE}" --timeout=300s
  kubectl rollout status deploy/argocd-application-controller \
                                                    -n "${ARGOCD_NAMESPACE}" --timeout=300s || \
  kubectl rollout status statefulset/argocd-application-controller \
                                                    -n "${ARGOCD_NAMESPACE}" --timeout=300s
  kubectl get pods -n "${ARGOCD_NAMESPACE}"
}

# ---------------------------------------------------------------------------
# 4. Retrieve initial admin password
# ---------------------------------------------------------------------------
get_password() {
  info "Fetching ArgoCD initial admin password..."
  local password
  password=$(kubectl -n "${ARGOCD_NAMESPACE}" get secret argocd-initial-admin-secret \
    -o jsonpath="{.data.password}" | base64 --decode)
  echo ""
  echo "============================================"
  echo "  ArgoCD admin password: ${password}"
  echo "============================================"
  echo ""
  echo "${password}" > /tmp/argocd-password.txt
  info "Password also saved to /tmp/argocd-password.txt"
}

# ---------------------------------------------------------------------------
# 5. Login via CLI and apply RBAC
# ---------------------------------------------------------------------------
configure_argocd() {
  local password
  password=$(cat /tmp/argocd-password.txt)

  info "Port-forwarding ArgoCD server for CLI login (background)..."
  kubectl port-forward svc/argocd-server -n "${ARGOCD_NAMESPACE}" 8080:443 &
  PF_PID=$!
  sleep 5

  info "Logging in via ArgoCD CLI..."
  argocd login localhost:8080 \
    --username admin \
    --password "${password}" \
    --insecure

  info "Changing default admin password..."
  argocd account update-password \
    --current-password "${password}" \
    --new-password     "Admin@gitops123" \
    --insecure || warn "Password change failed — do it manually in the UI"

  info "Applying RBAC config..."
  kubectl apply -f "$(dirname "$0")/../manifests/rbac/"

  info "Registering the local cluster..."
  argocd cluster add minikube --insecure --yes 2>/dev/null || \
    info "Cluster already registered."

  kill "${PF_PID}" 2>/dev/null || true
}

# ---------------------------------------------------------------------------
# 6. Apply App-of-Apps
# ---------------------------------------------------------------------------
apply_app_of_apps() {
  info "Applying App-of-Apps root application..."
  kubectl apply -f "$(dirname "$0")/../apps/app-of-apps.yaml"
  info "App-of-Apps registered. ArgoCD will now manage all sub-applications."
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
main() {
  info "=== ArgoCD Installation ==="
  create_namespace
  install_argocd
  wait_for_argocd
  get_password
  configure_argocd
  apply_app_of_apps

  echo ""
  info "ArgoCD is ready!"
  info "Run:  kubectl port-forward svc/argocd-server -n argocd 8080:443"
  info "Then open: https://localhost:8080  (admin / Admin@gitops123)"
  echo ""
  info "Run script 03 next to install monitoring."
}

main "$@"
