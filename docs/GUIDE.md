# Complete GitOps Setup Guide
## Minikube + ArgoCD + Prometheus + Grafana

---

## Table of Contents

1. [Prerequisites](#1-prerequisites)
2. [Start Minikube](#2-start-minikube)
3. [Install ArgoCD](#3-install-argocd)
4. [GitOps Repository Structure](#4-gitops-repository-structure)
5. [Deploy Sample App via ArgoCD](#5-deploy-sample-app-via-argocd)
6. [Simulate a GitOps Update](#6-simulate-a-gitops-update)
7. [Install Monitoring Stack](#7-install-monitoring-stack)
8. [Grafana Dashboards](#8-grafana-dashboards)
9. [Alerting](#9-alerting)
10. [Security Hardening](#10-security-hardening)
11. [Troubleshooting](#11-troubleshooting)
12. [Optional Enhancements](#12-optional-enhancements)

---

## 1. Prerequisites

### Minimum system requirements

| Resource | Minimum | Recommended |
|----------|---------|-------------|
| CPU      | 4 cores | 6+ cores    |
| RAM      | 8 GB    | 16 GB       |
| Disk     | 40 GB   | 60 GB       |

### Required tools

```bash
# Check what you have
minikube version    # >= 1.32
kubectl version     # >= 1.28
helm version        # >= 3.14
argocd version      # >= 2.10
docker version      # >= 24
```

### Install everything (Linux / macOS)

```bash
bash scripts/01-setup-minikube.sh
```

### Windows (run in PowerShell as Admin)

```powershell
winget install Kubernetes.minikube
winget install Kubernetes.kubectl
winget install Helm.Helm
# ArgoCD CLI: download from https://github.com/argoproj/argo-cd/releases
```

---

## 2. Start Minikube

```bash
minikube start \
  --cpus=4 \
  --memory=8192 \
  --disk-size=40g \
  --driver=docker \
  --kubernetes-version=stable \
  --addons=ingress,metrics-server,dashboard

# Verify
kubectl cluster-info
kubectl get nodes -o wide
```

Expected output:
```
NAME       STATUS   ROLES           AGE   VERSION
minikube   Ready    control-plane   30s   v1.29.x
```

### Add Helm repos

```bash
helm repo add argo                 https://argoproj.github.io/argo-helm
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo add grafana              https://grafana.github.io/helm-charts
helm repo update
```

---

## 3. Install ArgoCD

### 3a. Create namespace

```bash
kubectl create namespace argocd
```

### 3b. Install via Helm

```bash
helm install argocd argo/argo-cd \
  --namespace argocd \
  --version 7.7.3 \
  --values helm/argocd-values.yaml \
  --wait
```

### 3c. Get admin password

```bash
kubectl -n argocd get secret argocd-initial-admin-secret \
  -o jsonpath="{.data.password}" | base64 -d
```

### 3d. Access the ArgoCD UI

```bash
# In a separate terminal:
kubectl port-forward svc/argocd-server -n argocd 8080:443

# Open: https://localhost:8080
# Login: admin / <password from above>
```

### 3e. Login via CLI

```bash
argocd login localhost:8080 \
  --username admin \
  --password <PASSWORD> \
  --insecure

# Change default password
argocd account update-password
```

### 3f. Apply RBAC config

```bash
kubectl apply -f manifests/rbac/argocd-rbac.yaml
```

---

## 4. GitOps Repository Structure

```
agro-cd/
├── apps/                          # ArgoCD Application CRDs (what ArgoCD manages)
│   ├── app-of-apps.yaml           ← Root app — registers all sub-apps
│   ├── sample-app.yaml            ← Points to environments/dev/
│   └── monitoring.yaml            ← Points to Helm chart
│
├── manifests/                     # Raw Kubernetes manifests (the truth)
│   ├── namespaces/
│   │   └── namespaces.yaml
│   ├── sample-app/
│   │   ├── deployment.yaml
│   │   ├── service.yaml
│   │   ├── hpa.yaml
│   │   ├── poddisruptionbudget.yaml
│   │   └── servicemonitor.yaml
│   ├── grafana/
│   │   ├── sample-app-dashboard.yaml
│   │   └── prometheus-alerts.yaml
│   └── rbac/
│       ├── argocd-rbac.yaml
│       └── monitoring-rbac.yaml
│
├── helm/                          # Helm values (GitOps-managed config)
│   ├── argocd-values.yaml
│   └── prometheus-values.yaml
│
└── environments/                  # Kustomize overlays per environment
    ├── base/
    │   └── kustomization.yaml     ← Shared base
    ├── dev/
    │   └── kustomization.yaml     ← 1 replica, debug logging
    └── prod/
        └── kustomization.yaml     ← 3 replicas, strict limits
```

### Fork this repo and update Git URLs

Before deploying, replace `YOUR_USERNAME` in these files:

```bash
grep -r "YOUR_USERNAME" apps/ --include="*.yaml"
# → apps/app-of-apps.yaml
# → apps/sample-app.yaml
# → apps/monitoring.yaml
```

Then:
```bash
sed -i 's/YOUR_USERNAME/your-actual-username/g' apps/*.yaml
git commit -am "Configure repo URLs"
git push
```

### Register the App-of-Apps

```bash
kubectl apply -f apps/app-of-apps.yaml
```

ArgoCD now watches `apps/` and auto-creates all sub-applications.

---

## 5. Deploy Sample App via ArgoCD

ArgoCD will auto-deploy once `app-of-apps.yaml` is applied. To force immediate sync:

```bash
# Via CLI
argocd app sync sample-app
argocd app wait sample-app --health --sync

# Via kubectl
kubectl get applications -n argocd
kubectl describe application sample-app -n argocd

# Check the deployed pods
kubectl get pods -n apps -w
```

### Test the app

```bash
kubectl port-forward svc/sample-app -n apps 8888:80
curl http://localhost:8888
# → Hello from GitOps! Pod: sample-app-xxx | Namespace: apps

curl http://localhost:8888/healthz
# → OK
```

---

## 6. Simulate a GitOps Update

This is the core of GitOps — the cluster state always reflects Git.

### Step-by-step

```bash
# 1. Make a change (e.g., update image tag or environment variable)
vim manifests/sample-app/deployment.yaml

# Change: image: hashicorp/http-echo:0.2.3
#     to: image: hashicorp/http-echo:latest
# Or change the -text= argument to something new

# 2. Commit and push
git add manifests/sample-app/deployment.yaml
git commit -m "feat: update sample-app response text"
git push origin main

# 3. Watch ArgoCD detect the change (within ~3 minutes by default)
watch argocd app get sample-app

# 4. Force immediate sync (optional)
argocd app sync sample-app

# 5. Watch rolling update
kubectl rollout status deploy/sample-app -n apps -w
# Waiting for deployment "sample-app" rollout to finish: 1 out of 2 new replicas updated...
# Waiting for deployment "sample-app" rollout to finish: 1 old replicas are pending termination...
# deployment "sample-app" successfully rolled out

# 6. Verify
curl http://localhost:8888
```

### Rollback via Git (not kubectl!)

```bash
# GitOps rollback = git revert
git revert HEAD
git push origin main
# ArgoCD will sync the revert automatically
```

---

## 7. Install Monitoring Stack

```bash
kubectl create namespace monitoring

helm install kube-prometheus-stack prometheus-community/kube-prometheus-stack \
  --namespace monitoring \
  --version 65.3.1 \
  --values helm/prometheus-values.yaml \
  --set grafana.adminPassword=grafana123 \
  --wait \
  --timeout 15m
```

### Verify

```bash
kubectl get pods -n monitoring
# NAME                                                   READY   STATUS    RESTARTS
# alertmanager-kube-prometheus-stack-alertmanager-0      2/2     Running   0
# kube-prometheus-stack-grafana-xxx                      3/3     Running   0
# kube-prometheus-stack-kube-state-metrics-xxx           1/1     Running   0
# kube-prometheus-stack-operator-xxx                     1/1     Running   0
# prometheus-kube-prometheus-stack-prometheus-0          2/2     Running   0
```

### Apply ServiceMonitor (Prometheus scrapes sample-app)

```bash
kubectl apply -f manifests/sample-app/servicemonitor.yaml
```

### Apply PrometheusRule (custom alerts)

```bash
kubectl apply -f manifests/grafana/prometheus-alerts.yaml
```

---

## 8. Grafana Dashboards

### Access Grafana

```bash
kubectl port-forward svc/kube-prometheus-stack-grafana -n monitoring 3000:80
# Open: http://localhost:3000
# Login: admin / grafana123
```

### Pre-installed dashboards (loaded via Helm values)

| Dashboard              | Grafana ID | What it shows                     |
|------------------------|------------|-----------------------------------|
| Kubernetes Cluster     | 6417       | Node CPU/RAM, pod counts          |
| Kubernetes Pods        | 6336       | Per-pod CPU, memory, restarts     |
| ArgoCD                 | 14584      | Sync status, app health           |
| Node Exporter Full     | 1860       | Host-level metrics                |
| sample-app (custom)    | ConfigMap  | App-specific metrics + HPA        |

### Apply custom dashboard ConfigMap

```bash
kubectl apply -f manifests/grafana/sample-app-dashboard.yaml
# Grafana sidecar auto-loads it within ~30 seconds
```

### Useful PromQL queries

```promql
# Request rate
sum(rate(http_requests_total{namespace="apps"}[5m]))

# Pod CPU %
sum by (pod) (
  rate(container_cpu_usage_seconds_total{namespace="apps",container="sample-app"}[5m])
) * 100

# Memory usage MB
sum by (pod) (
  container_memory_working_set_bytes{namespace="apps",container="sample-app"}
) / 1024 / 1024

# ArgoCD app sync status
argocd_app_info{name="sample-app"}

# HPA replica count
kube_horizontalpodautoscaler_status_current_replicas{namespace="apps"}
```

---

## 9. Alerting

### PrometheusRule alerts defined

| Alert                   | Trigger                              | Severity |
|-------------------------|--------------------------------------|----------|
| SampleAppDown           | 0 ready replicas for 1m              | critical |
| SampleAppHighCPU        | CPU > 80% for 5m                     | warning  |
| SampleAppHighMemory     | Memory > 85% for 5m                  | warning  |
| SampleAppHPAMaxedOut    | HPA at max replicas for 10m          | warning  |
| ArgoCDAppDegraded       | ArgoCD app health = Degraded for 5m  | critical |
| ArgoCDAppOutOfSync      | ArgoCD app OutOfSync for 15m         | warning  |

### Access Alertmanager

```bash
kubectl port-forward svc/alertmanager-kube-prometheus-stack-alertmanager \
  -n monitoring 9093:9093
# Open: http://localhost:9093
```

### Trigger a test alert

```bash
# Scale deployment to 0 to trigger SampleAppDown
kubectl scale deploy/sample-app -n apps --replicas=0
# Wait 1 minute → check Prometheus Alerts tab and Alertmanager
kubectl scale deploy/sample-app -n apps --replicas=2  # restore
```

---

## 10. Security Hardening

### Secrets management

```bash
# Never put secrets in Git plaintext!
# Use Sealed Secrets (Bitnami) or External Secrets Operator

# Install Sealed Secrets controller
helm install sealed-secrets sealed-secrets/sealed-secrets \
  -n kube-system

# Seal a secret
kubectl create secret generic my-secret \
  --from-literal=password=supersecret \
  --dry-run=client -o yaml | \
  kubeseal --format yaml > manifests/sample-app/my-secret-sealed.yaml

# The sealed YAML is safe to commit to Git
git add manifests/sample-app/my-secret-sealed.yaml
git commit -m "Add sealed secret"
```

### Network policies

```bash
# Isolate the apps namespace — only allow ingress from monitoring
kubectl apply -f - <<EOF
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: allow-monitoring-scrape
  namespace: apps
spec:
  podSelector:
    matchLabels:
      app: sample-app
  ingress:
    - from:
        - namespaceSelector:
            matchLabels:
              monitoring: enabled
      ports:
        - port: 8080
    - from: []
      ports:
        - port: 8080   # allow all for demo; tighten in prod
EOF
```

### Pod security

All manifests in this repo already enforce:
- `runAsNonRoot: true`
- `readOnlyRootFilesystem: true`
- `allowPrivilegeEscalation: false`
- `capabilities: drop: [ALL]`

---

## 11. Troubleshooting

### ArgoCD

```bash
# App stuck in Progressing
kubectl describe application sample-app -n argocd
argocd app logs sample-app

# Repo connection issues
argocd repo list
argocd repo get https://github.com/YOUR_USERNAME/agro-cd.git

# Force hard refresh (clear cache)
argocd app get sample-app --hard-refresh

# Check ArgoCD server logs
kubectl logs -n argocd deploy/argocd-server --tail=50
kubectl logs -n argocd deploy/argocd-repo-server --tail=50
```

### Prometheus

```bash
# Check targets being scraped
kubectl port-forward svc/prometheus-kube-prometheus-stack-prometheus \
  -n monitoring 9090:9090
# Open: http://localhost:9090/targets

# ServiceMonitor not picked up
kubectl get servicemonitor -n monitoring
kubectl describe servicemonitor sample-app -n monitoring

# Check Prometheus Operator logs
kubectl logs -n monitoring deploy/kube-prometheus-stack-operator --tail=50
```

### Pods not starting

```bash
kubectl describe pod <pod-name> -n apps
kubectl logs <pod-name> -n apps --previous

# OOMKilled → increase memory limits
# ImagePullBackOff → check image name/tag
# Pending → check node resources: kubectl describe node minikube
```

### Minikube resource pressure

```bash
minikube status
kubectl top nodes
kubectl top pods --all-namespaces --sort-by=memory

# If out of memory:
minikube stop
minikube start --memory=10240  # 10 GB
```

### Reset everything

```bash
minikube delete
minikube start --cpus=4 --memory=8192 --disk-size=40g --driver=docker
# Then re-run scripts 01–04
```

---

## 12. Optional Enhancements

### A. Ingress (hostname-based routing)

```bash
minikube addons enable ingress
kubectl apply -f - <<EOF
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: sample-app
  namespace: apps
  annotations:
    nginx.ingress.kubernetes.io/rewrite-target: /
spec:
  ingressClassName: nginx
  rules:
    - host: sample-app.local
      http:
        paths:
          - path: /
            pathType: Prefix
            backend:
              service:
                name: sample-app
                port:
                  number: 80
EOF

# Add to /etc/hosts
echo "$(minikube ip)  sample-app.local argocd.local grafana.local" | sudo tee -a /etc/hosts
curl http://sample-app.local
```

### B. Load testing to trigger HPA

```bash
# Install hey (HTTP load generator)
go install github.com/rakyll/hey@latest

# Port-forward sample-app
kubectl port-forward svc/sample-app -n apps 8888:80 &

# Generate load
hey -z 5m -c 50 http://localhost:8888

# Watch HPA scale
watch kubectl get hpa,pods -n apps
```

### C. Multi-environment promotion

```bash
# Promote dev → prod by updating the prod kustomization
vim environments/prod/kustomization.yaml

# Update image tag in prod patch
git commit -am "promote: sample-app v1.1.0 to prod"
git push

# ArgoCD syncs prod automatically (if automated) or manually:
argocd app sync sample-app-prod
```

### D. GitHub Actions CI/CD Integration

```yaml
# .github/workflows/gitops-update.yml
name: Update image tag in GitOps repo
on:
  push:
    branches: [main]
    paths: [src/**]
jobs:
  update-manifest:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - name: Build and push image
        run: |
          docker build -t ghcr.io/${{ github.repository }}:${{ github.sha }} .
          docker push ghcr.io/${{ github.repository }}:${{ github.sha }}
      - name: Update manifest
        run: |
          sed -i "s|image:.*|image: ghcr.io/${{ github.repository }}:${{ github.sha }}|" \
            manifests/sample-app/deployment.yaml
          git config user.email "bot@github.com"
          git config user.name  "GitHub Bot"
          git commit -am "ci: bump image to ${{ github.sha }}"
          git push
```
