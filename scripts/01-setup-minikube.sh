#!/usr/bin/env bash
# =============================================================================
# Script 01 — Install prerequisites and start Minikube
# Run this ONCE on a fresh machine.
# =============================================================================
set -euo pipefail

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; NC='\033[0m'
info()  { echo -e "${GREEN}[INFO]${NC}  $*"; }
warn()  { echo -e "${YELLOW}[WARN]${NC}  $*"; }
error() { echo -e "${RED}[ERROR]${NC} $*"; exit 1; }

# ---------------------------------------------------------------------------
# 1. Detect OS and install Minikube
# ---------------------------------------------------------------------------
install_minikube() {
  if command -v minikube &>/dev/null; then
    info "minikube already installed: $(minikube version --short)"
    return
  fi

  info "Installing minikube..."
  case "$(uname -s)" in
    Linux)
      curl -LO https://storage.googleapis.com/minikube/releases/latest/minikube-linux-amd64
      sudo install minikube-linux-amd64 /usr/local/bin/minikube
      rm minikube-linux-amd64
      ;;
    Darwin)
      brew install minikube
      ;;
    MINGW*|CYGWIN*|MSYS*)
      warn "Windows detected — install minikube via: winget install Kubernetes.minikube"
      warn "Or download from: https://minikube.sigs.k8s.io/docs/start/"
      ;;
    *)
      error "Unsupported OS: $(uname -s)"
      ;;
  esac
}

# ---------------------------------------------------------------------------
# 2. Install kubectl
# ---------------------------------------------------------------------------
install_kubectl() {
  if command -v kubectl &>/dev/null; then
    info "kubectl already installed: $(kubectl version --client --short 2>/dev/null || kubectl version --client)"
    return
  fi

  info "Installing kubectl..."
  case "$(uname -s)" in
    Linux)
      KUBECTL_VERSION=$(curl -s https://dl.k8s.io/release/stable.txt)
      curl -LO "https://dl.k8s.io/release/${KUBECTL_VERSION}/bin/linux/amd64/kubectl"
      sudo install kubectl /usr/local/bin/kubectl
      rm kubectl
      ;;
    Darwin)
      brew install kubectl
      ;;
    MINGW*|CYGWIN*|MSYS*)
      warn "Windows: install kubectl via: winget install Kubernetes.kubectl"
      ;;
  esac
}

# ---------------------------------------------------------------------------
# 3. Install Helm
# ---------------------------------------------------------------------------
install_helm() {
  if command -v helm &>/dev/null; then
    info "helm already installed: $(helm version --short)"
    return
  fi

  info "Installing helm..."
  case "$(uname -s)" in
    Linux)
      curl https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash
      ;;
    Darwin)
      brew install helm
      ;;
    MINGW*|CYGWIN*|MSYS*)
      warn "Windows: install helm via: winget install Helm.Helm"
      ;;
  esac
}

# ---------------------------------------------------------------------------
# 4. Install ArgoCD CLI
# ---------------------------------------------------------------------------
install_argocd_cli() {
  if command -v argocd &>/dev/null; then
    info "argocd CLI already installed: $(argocd version --client --short 2>/dev/null | head -1)"
    return
  fi

  info "Installing argocd CLI..."
  case "$(uname -s)" in
    Linux)
      ARGOCD_VERSION=$(curl -s https://api.github.com/repos/argoproj/argo-cd/releases/latest \
        | grep '"tag_name"' | sed -E 's/.*"([^"]+)".*/\1/')
      curl -sSL -o /tmp/argocd \
        "https://github.com/argoproj/argo-cd/releases/download/${ARGOCD_VERSION}/argocd-linux-amd64"
      sudo install /tmp/argocd /usr/local/bin/argocd
      ;;
    Darwin)
      brew install argocd
      ;;
    MINGW*|CYGWIN*|MSYS*)
      warn "Windows: download argocd CLI from https://github.com/argoproj/argo-cd/releases"
      ;;
  esac
}

# ---------------------------------------------------------------------------
# 5. Start Minikube with enough resources
# ---------------------------------------------------------------------------
start_minikube() {
  if minikube status &>/dev/null 2>&1; then
    info "Minikube already running."
    minikube status
    return
  fi

  info "Starting Minikube (4 CPUs, 8 GB RAM, 40 GB disk)..."
  minikube start \
    --cpus=4 \
    --memory=8192 \
    --disk-size=40g \
    --driver=docker \
    --kubernetes-version=stable \
    --addons=ingress,metrics-server,dashboard

  info "Enabling additional addons..."
  minikube addons enable ingress-dns   || warn "ingress-dns addon not available — skipping"
  minikube addons enable registry      || warn "registry addon not available — skipping"

  info "Minikube started successfully."
  kubectl cluster-info
}

# ---------------------------------------------------------------------------
# 6. Add Helm repos
# ---------------------------------------------------------------------------
setup_helm_repos() {
  info "Adding Helm repositories..."
  helm repo add argo          https://argoproj.github.io/argo-helm
  helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
  helm repo add grafana       https://grafana.github.io/helm-charts
  helm repo add stable        https://charts.helm.sh/stable  || true
  helm repo update
  info "Helm repos ready."
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
main() {
  info "=== GitOps Bootstrap: Prerequisites ==="
  install_minikube
  install_kubectl
  install_helm
  install_argocd_cli
  start_minikube
  setup_helm_repos

  echo ""
  info "=== Cluster Info ==="
  kubectl get nodes -o wide
  echo ""
  info "All prerequisites installed. Run script 02 next."
}

main "$@"
