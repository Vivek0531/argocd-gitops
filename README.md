# GitOps Pipeline — Minikube + ArgoCD + Prometheus + Grafana

## Architecture

```
┌─────────────────────────────────────────────────────────────────┐
│                        LOCAL MACHINE                            │
│                                                                 │
│  ┌──────────┐    git push    ┌──────────────────────────────┐   │
│  │Developer │ ─────────────▶ │   Git Repository (GitHub)    │   │
│  └──────────┘                └──────────────┬───────────────┘   │
│                                             │ poll/webhook       │
│  ┌──────────────────────────────────────────▼───────────────┐   │
│  │                  MINIKUBE CLUSTER                         │   │
│  │                                                           │   │
│  │  ┌─────────────────────────────────────────────────────┐ │   │
│  │  │  namespace: argocd                                  │ │   │
│  │  │  ┌───────────┐  sync  ┌─────────────────────────┐  │ │   │
│  │  │  │  ArgoCD   │ ─────▶ │  App Manifests (K8s)    │  │ │   │
│  │  │  │  Server   │        └─────────────────────────┘  │ │   │
│  │  │  └───────────┘                                      │ │   │
│  │  └─────────────────────────────────────────────────────┘ │   │
│  │                                                           │   │
│  │  ┌─────────────────────────────────────────────────────┐ │   │
│  │  │  namespace: apps                                    │ │   │
│  │  │  ┌───────────────┐    ┌────────────────────────┐   │ │   │
│  │  │  │  sample-app   │    │  sample-app-v2 (canary)│   │ │   │
│  │  │  │  Deployment   │    │  Deployment            │   │ │   │
│  │  │  │  Service      │    │  Service               │   │ │   │
│  │  │  │  HPA          │    │  HPA                   │   │ │   │
│  │  │  └───────────────┘    └────────────────────────┘   │ │   │
│  │  └─────────────────────────────────────────────────────┘ │   │
│  │                                                           │   │
│  │  ┌─────────────────────────────────────────────────────┐ │   │
│  │  │  namespace: monitoring                              │ │   │
│  │  │  ┌────────────┐  scrape  ┌───────────────────────┐ │ │   │
│  │  │  │ Prometheus │ ◀─────── │  ServiceMonitor CRDs  │ │ │   │
│  │  │  └─────┬──────┘          └───────────────────────┘ │ │   │
│  │  │        │ datasource                                  │ │   │
│  │  │  ┌─────▼──────┐                                     │ │   │
│  │  │  │  Grafana   │ ◀── Dashboards + Alerts             │ │   │
│  │  │  └────────────┘                                     │ │   │
│  │  └─────────────────────────────────────────────────────┘ │   │
│  └───────────────────────────────────────────────────────────┘   │
└─────────────────────────────────────────────────────────────────┘
```

## GitOps Flow

```
Code Change → git commit → git push
     │
     ▼
GitHub Repository
     │
     │ (ArgoCD polls every 3 min or webhook)
     ▼
ArgoCD detects drift
     │
     ▼
ArgoCD syncs manifests → Kubernetes applies
     │
     ▼
Prometheus scrapes metrics → Grafana dashboards update
```

## Directory Structure

```
agro-cd/
├── README.md
├── apps/                          # ArgoCD Application CRDs
│   ├── sample-app.yaml
│   ├── monitoring.yaml
│   └── app-of-apps.yaml           # Root app managing all others
├── manifests/                     # Raw Kubernetes manifests
│   ├── namespaces/
│   ├── sample-app/
│   └── rbac/
├── helm/                          # Helm values overrides
│   ├── prometheus-values.yaml
│   └── grafana-values.yaml
├── environments/                  # Kustomize overlays per env
│   ├── base/
│   ├── dev/
│   └── prod/
└── scripts/                       # Bootstrap & helper scripts
    ├── 01-setup-minikube.sh
    ├── 02-install-argocd.sh
    ├── 03-install-monitoring.sh
    ├── 04-deploy-sample-app.sh
    ├── 05-verify.sh
    ├── 06-apply-dev.sh
    └── 06-apply-dev.ps1
```

## Quick Start

```bash
# 1. Prerequisites
bash scripts/01-setup-minikube.sh

# 2. ArgoCD
bash scripts/02-install-argocd.sh

# 3. Monitoring stack
bash scripts/03-install-monitoring.sh

# 4. Sample app via ArgoCD
bash scripts/04-deploy-sample-app.sh

# 5. Apply dev overlay (kustomize)
# This uses kustomize with LoadRestrictionsNone because the overlay references manifests outside the overlay folder.
bash scripts/06-apply-dev.sh

# 6. Verify everything
bash scripts/05-verify.sh
```

> Windows tip: If you do not have a working Bash shell, install Git Bash or a WSL distro.
> Then run the bash scripts from Git Bash, or use `powershell -File scripts\06-apply-dev.ps1` for the dev overlay step.

## Access URLs (after minikube tunnel)

| Service    | URL                        | Credentials         |
|------------|----------------------------|---------------------|
| ArgoCD UI  | http://localhost:8080      | admin / (see below) |
| Grafana    | http://localhost:3000      | admin / grafana123  |
| Sample App | http://localhost:30080     | —                   |

Get ArgoCD password:
```bash
kubectl -n argocd get secret argocd-initial-admin-secret \
  -o jsonpath="{.data.password}" | base64 -d
```
