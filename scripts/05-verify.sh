#!/usr/bin/env bash
# =============================================================================
# Script 05 — Verify entire GitOps stack health
# =============================================================================
set -euo pipefail

GREEN='\033[0;32m'; RED='\033[0;31m'; YELLOW='\033[1;33m'; CYAN='\033[0;36m'; NC='\033[0m'
ok()   { echo -e "  ${GREEN}✔${NC}  $*"; }
fail() { echo -e "  ${RED}✘${NC}  $*"; FAILURES=$((FAILURES+1)); }
warn() { echo -e "  ${YELLOW}⚠${NC}  $*"; }
hdr()  { echo -e "\n${CYAN}── $* ──${NC}"; }

FAILURES=0

# ---------------------------------------------------------------------------
check_minikube() {
  hdr "Minikube"
  if minikube status | grep -q "Running"; then
    ok "Minikube is running"
    ok "IP: $(minikube ip)"
  else
    fail "Minikube not running"
  fi

  hdr "Cluster Nodes"
  kubectl get nodes -o wide
}

# ---------------------------------------------------------------------------
check_argocd() {
  hdr "ArgoCD"
  local pods
  pods=$(kubectl get pods -n argocd --no-headers 2>/dev/null)
  if echo "${pods}" | grep -q "Running"; then
    ok "ArgoCD pods running"
    echo "${pods}"
  else
    fail "ArgoCD pods not healthy"
    echo "${pods}"
  fi

  hdr "ArgoCD Applications"
  kubectl get applications -n argocd 2>/dev/null || warn "No applications found yet"
}

# ---------------------------------------------------------------------------
check_monitoring() {
  hdr "Prometheus"
  if kubectl get pods -n monitoring -l app.kubernetes.io/name=prometheus \
       --no-headers 2>/dev/null | grep -q "Running"; then
    ok "Prometheus is running"
  else
    fail "Prometheus pods not healthy"
    kubectl get pods -n monitoring 2>/dev/null | grep prometheus
  fi

  hdr "Grafana"
  if kubectl get pods -n monitoring -l app.kubernetes.io/name=grafana \
       --no-headers 2>/dev/null | grep -q "Running"; then
    ok "Grafana is running"
  else
    fail "Grafana pods not healthy"
  fi

  hdr "Alertmanager"
  if kubectl get pods -n monitoring -l app.kubernetes.io/name=alertmanager \
       --no-headers 2>/dev/null | grep -q "Running"; then
    ok "Alertmanager is running"
  else
    warn "Alertmanager not running (non-critical)"
  fi
}

# ---------------------------------------------------------------------------
check_sample_app() {
  hdr "Sample Application"
  local pods
  pods=$(kubectl get pods -n apps --no-headers 2>/dev/null)
  if echo "${pods}" | grep -q "Running"; then
    ok "sample-app pods running"
    echo "${pods}"
  else
    warn "sample-app pods not running (deploy with script 04)"
  fi

  hdr "Services"
  kubectl get svc -n apps 2>/dev/null || warn "No services in apps namespace"

  hdr "HPA Status"
  kubectl get hpa -n apps 2>/dev/null || warn "No HPAs found"
}

# ---------------------------------------------------------------------------
check_service_monitors() {
  hdr "ServiceMonitors (Prometheus scrape targets)"
  kubectl get servicemonitors --all-namespaces 2>/dev/null || \
    warn "No ServiceMonitors found — monitoring may not scrape custom apps"
}

# ---------------------------------------------------------------------------
check_rbac() {
  hdr "RBAC"
  kubectl get clusterrolebindings | grep -E "argocd|monitoring|gitops" || \
    warn "Custom ClusterRoleBindings not found"
}

# ---------------------------------------------------------------------------
print_port_forwards() {
  hdr "Port-Forward Commands"
  echo "  ArgoCD UI:"
  echo "    kubectl port-forward svc/argocd-server -n argocd 8080:443"
  echo "    → https://localhost:8080  (admin / Admin@gitops123)"
  echo ""
  echo "  Grafana:"
  echo "    kubectl port-forward svc/kube-prometheus-stack-grafana -n monitoring 3000:80"
  echo "    → http://localhost:3000   (admin / grafana123)"
  echo ""
  echo "  Prometheus:"
  echo "    kubectl port-forward svc/prometheus-kube-prometheus-stack-prometheus -n monitoring 9090:9090"
  echo "    → http://localhost:9090"
  echo ""
  echo "  Sample App:"
  echo "    kubectl port-forward svc/sample-app -n apps 8888:80"
  echo "    → http://localhost:8888"
}

# ---------------------------------------------------------------------------
main() {
  echo ""
  echo "╔══════════════════════════════════════════╗"
  echo "║  GitOps Stack Health Check               ║"
  echo "╚══════════════════════════════════════════╝"

  check_minikube
  check_argocd
  check_monitoring
  check_sample_app
  check_service_monitors
  check_rbac
  print_port_forwards

  echo ""
  if [[ "${FAILURES}" -eq 0 ]]; then
    echo -e "${GREEN}All checks passed!${NC}"
  else
    echo -e "${RED}${FAILURES} check(s) failed — review output above.${NC}"
    exit 1
  fi
}

main "$@"
