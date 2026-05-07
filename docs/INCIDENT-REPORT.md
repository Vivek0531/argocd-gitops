# GitOps Stack — Issue Report & Resolution Guide

**Environment:** Windows 11 Home · Minikube (Docker driver) · WSL2 · ArgoCD · Prometheus · Grafana  
**Date:** 2026-05-07  
**Status:** Resolved ✔  

---

## Table of Contents

1. [Infrastructure Overview](#1-infrastructure-overview)
2. [Issue #1 — Minikube Memory Limit Exceeded](#2-issue-1--minikube-memory-limit-exceeded)
3. [Issue #2 — Helm Not Installed](#3-issue-2--helm-not-installed)
4. [Issue #3 — ArgoCD Black Screen (HTTPS Redirect)](#4-issue-3--argocd-black-screen-https-redirect)
5. [Issue #4 — Port 8080 Already In Use](#5-issue-4--port-8080-already-in-use)
6. [Issue #5 — Preview Pane Cannot Render Services](#6-issue-5--preview-pane-cannot-render-services)
7. [Issue #6 — minikube service Assigns Random Ports](#7-issue-6--minikube-service-assigns-random-ports)
8. [Issue #7 — kubectl port-forward wsasend Errors (Windows)](#8-issue-7--kubectl-port-forward-wsasend-errors-windows)
9. [Issue #8 — No Git Repository for ArgoCD](#9-issue-8--no-git-repository-for-argocd)
10. [Issue #9 — Git Daemon Windows Path Failure](#10-issue-9--git-daemon-windows-path-failure)
11. [Issue #10 — Kustomize Load Restriction (OutOfSync)](#11-issue-10--kustomize-load-restriction-outofsync)
12. [Issue #11 — NodePort 30080 Conflict Across Environments](#12-issue-11--nodeport-30080-conflict-across-environments)
13. [Issue #12 — Environments Not Visible in ArgoCD UI](#13-issue-12--environments-not-visible-in-argocd-ui)
14. [Missing Configurations Summary](#14-missing-configurations-summary)
15. [Alternate Approaches](#15-alternate-approaches)
16. [Required Infrastructure Checklist](#16-required-infrastructure-checklist)
17. [Final Working Architecture](#17-final-working-architecture)

---

## 1. Infrastructure Overview

```
┌──────────────────────────────────────────────────────────────────────┐
│  HOST: Windows 11 Home + WSL2 + Docker Desktop                       │
│                                                                       │
│  ┌──────────────────────────────────────────────────────────────┐    │
│  │  MINIKUBE (Docker driver) — 192.168.49.2                     │    │
│  │                                                               │    │
│  │  namespace: argocd          namespace: monitoring             │    │
│  │  ┌─────────────────┐       ┌──────────────────────────────┐  │    │
│  │  │ argocd-server   │       │ kube-prometheus-stack        │  │    │
│  │  │ argocd-repo-svc │       │  ├─ Prometheus               │  │    │
│  │  │ argocd-redis    │       │  ├─ Grafana                  │  │    │
│  │  │ argocd-dex      │       │  ├─ Alertmanager             │  │    │
│  │  └─────────────────┘       │  └─ kube-state-metrics       │  │    │
│  │                             └──────────────────────────────┘  │    │
│  │  namespace: apps            namespace: apps-dev               │    │
│  │  ┌─────────────────┐       ┌──────────────────────────────┐  │    │
│  │  │ sample-app x2   │       │ sample-app x1 (dev overlay)  │  │    │
│  │  │ (base manifests)│       └──────────────────────────────┘  │    │
│  │  └─────────────────┘                                          │    │
│  │                             namespace: apps-prod              │    │
│  │                            ┌──────────────────────────────┐  │    │
│  │                            │ sample-app x3 (prod overlay) │  │    │
│  │                            └──────────────────────────────┘  │    │
│  └──────────────────────────────────────────────────────────────┘    │
│                                                                       │
│  Git HTTP Server (Node.js) :9419 ←── ArgoCD repo-server              │
│  GitOps Dashboard (Node.js) :4000  ←── Preview pane                  │
└──────────────────────────────────────────────────────────────────────┘
```

---

## 2. Issue #1 — Minikube Memory Limit Exceeded

### Description
When starting Minikube with `--memory=8192`, the command failed because Docker Desktop
was configured with only **7787 MB** of total RAM, which is less than the requested 8192 MB.

### Error
```
X Exiting due to MK_USAGE: Docker Desktop has only 7787MB memory
  but you specified 8192MB
```

### Root Cause
Minikube with the Docker driver inherits Docker Desktop's memory ceiling.
The requested allocation exceeded the Docker Desktop limit.

### Resolution Applied
Reduced Minikube memory to **6144 MB** (6 GB), safely within Docker Desktop's limit.
Minikube reused its existing profile so no flags were needed on restart:

```bash
minikube start --cpus=4 --memory=6144 --disk-size=40g --driver=docker
```

### Alternate Steps

**Option A — Increase Docker Desktop memory (recommended for production-like testing):**
1. Open Docker Desktop → Settings → Resources → Memory
2. Increase to 10–12 GB
3. Re-run with `--memory=8192`

**Option B — Use Hyper-V driver instead of Docker (Windows Pro/Enterprise only):**
```bash
minikube start --driver=hyperv --cpus=4 --memory=8192
```
Hyper-V does not share Docker Desktop's memory ceiling.

**Option C — Use WSL2 driver:**
```bash
minikube start --driver=wsl2 --cpus=4 --memory=6144
```

### Missing Configuration
The `scripts/01-setup-minikube.sh` should auto-detect Docker Desktop's available
memory and set `--memory` dynamically:

```bash
DOCKER_MEM=$(docker info --format '{{.MemTotal}}' | awk '{print int($1/1024/1024) - 512}')
minikube start --memory="${DOCKER_MEM}" ...
```

---

## 3. Issue #2 — Helm Not Installed

### Description
`helm` was not found in PATH on Git Bash (Windows). The install script assumed
Helm was pre-installed, but it was missing from the system.

### Error
```
/usr/bin/bash: line 2: helm: command not found
```

### Root Cause
Helm was never installed on the machine. The `scripts/01-setup-minikube.sh`
script only handles Linux/macOS installation paths and lacks Windows support.

### Resolution Applied
Downloaded the Helm Windows binary manually and installed it to `~/bin`:

```bash
HELM_VERSION=$(curl -fsSL --ssl-no-revoke \
  https://api.github.com/repos/helm/helm/releases/latest \
  | grep '"tag_name"' | sed -E 's/.*"([^"]+)".*/\1/')

curl -fsSL --ssl-no-revoke -o /tmp/helm.zip \
  "https://get.helm.sh/helm-${HELM_VERSION}-windows-amd64.zip"

unzip -o /tmp/helm.zip -d /tmp/helm-bin
mkdir -p ~/bin
cp /tmp/helm-bin/windows-amd64/helm.exe ~/bin/helm
export PATH="$HOME/bin:$PATH"
```

> **Note:** `--ssl-no-revoke` was required because Windows' Schannel TLS stack
> rejects certificates when CRL (Certificate Revocation List) servers are
> unreachable — common in corporate or offline environments.

### Alternate Steps

**Option A — Winget (recommended for Windows users):**
```powershell
winget install Helm.Helm
# Restart terminal to pick up PATH update
```

**Option B — Chocolatey:**
```powershell
choco install kubernetes-helm -y
```

**Option C — Scoop:**
```powershell
scoop install helm
```

### Missing Configuration
`scripts/01-setup-minikube.sh` must detect Windows (MINGW/MSYS) and use the
correct install method:

```bash
case "$(uname -s)" in
  MINGW*|CYGWIN*|MSYS*)
    winget install Helm.Helm 2>/dev/null || \
    choco install kubernetes-helm -y 2>/dev/null || \
    { mkdir -p ~/bin
      curl --ssl-no-revoke -Lo /tmp/helm.zip \
        "https://get.helm.sh/helm-${VER}-windows-amd64.zip"
      unzip /tmp/helm.zip -d /tmp/helm-bin
      cp /tmp/helm-bin/windows-amd64/helm.exe ~/bin/helm; }
    ;;
esac
```

---

## 4. Issue #3 — ArgoCD Black Screen (HTTPS Redirect)

### Description
After port-forwarding ArgoCD on `localhost:8080:443`, the preview pane and
browser showed a completely black/empty screen. The ArgoCD UI never loaded.

### Root Cause
ArgoCD serves **HTTPS on port 443** by default. When the browser connects
over plain HTTP (as the preview pane does), ArgoCD silently redirects to
HTTPS which the embedded browser couldn't handle — resulting in a black screen.

### First Attempt (Failed)
Patching the Deployment to add `--insecure` to container args caused a
`CrashLoopBackOff` because the arg format was wrong for the ArgoCD binary:

```bash
# ❌ This caused CrashLoopBackOff
kubectl patch deployment argocd-server -n argocd \
  --type='json' \
  -p='[{"op":"add","path":"/spec/template/spec/containers/0/args",
        "value":["--insecure"]}]'
```

### Resolution Applied
The correct method is patching the `argocd-cmd-params-cm` ConfigMap
(ArgoCD's official configuration channel), then restarting the server:

```bash
# ✔ Correct approach
kubectl patch configmap argocd-cmd-params-cm -n argocd \
  --type merge \
  -p '{"data":{"server.insecure":"true"}}'

kubectl rollout restart deployment/argocd-server -n argocd
kubectl rollout status  deployment/argocd-server -n argocd
```

Port-forward was also updated to use **port 80 (HTTP)** instead of 443:

```bash
# Before (HTTPS — caused black screen)
kubectl port-forward svc/argocd-server -n argocd 8081:443

# After (HTTP — works correctly)
kubectl port-forward svc/argocd-server -n argocd 8081:80
```

### Alternate Steps

**Option A — Use ArgoCD Helm values (clean install):**
```yaml
# helm/argocd-values.yaml
server:
  extraArgs:
    - --insecure
```
```bash
helm upgrade argocd argo/argo-cd \
  --namespace argocd \
  --values helm/argocd-values.yaml
```

**Option B — Use Ingress with TLS termination (production approach):**
```yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: argocd-ingress
  namespace: argocd
  annotations:
    nginx.ingress.kubernetes.io/ssl-passthrough: "true"
    nginx.ingress.kubernetes.io/backend-protocol: "HTTPS"
spec:
  ingressClassName: nginx
  rules:
    - host: argocd.local
      http:
        paths:
          - path: /
            pathType: Prefix
            backend:
              service:
                name: argocd-server
                port:
                  number: 443
```

### Missing Configuration
The `helm/argocd-values.yaml` file should include `server.insecure: true`
for local development environments from the start, and the Helm install
script should pass it:

```yaml
configs:
  params:
    server.insecure: true
```

---

## 5. Issue #4 — Port 8080 Already In Use

### Description
When the preview system attempted to restart the ArgoCD server, it failed
because port 8080 was still held by a stale `kubectl port-forward` process
from a previous session.

### Error
```
Unable to listen on port 8080: Listeners failed to create with the
following errors: [unable to create listener: Error listen tcp4
127.0.0.1:8080: bind: Only one usage of each socket address
(protocol/network address/port) is normally permitted.]
```

### Root Cause
`kubectl port-forward` processes do not automatically terminate when the
terminal session ends on Windows — they remain as orphan background processes.

### Resolution Applied
Identified the PID holding port 8080 and killed it via PowerShell:

```bash
# Find PID
netstat -ano | grep ":8080"
# TCP  127.0.0.1:8080  0.0.0.0:0  LISTENING  21116

# Kill it
powershell -Command "Stop-Process -Id 21116 -Force"
```

ArgoCD was then moved to **port 8081** to avoid future conflicts:

```json
{
  "name": "ArgoCD UI",
  "runtimeExecutable": "kubectl",
  "runtimeArgs": ["port-forward", "svc/argocd-server", "-n", "argocd", "8081:80"],
  "port": 8081
}
```

### Alternate Steps

**Kill all port-forward processes at once (Windows):**
```powershell
# PowerShell
Get-Process kubectl | Stop-Process -Force
```

**On Linux/macOS:**
```bash
pkill -f "kubectl port-forward"
```

**Prevent orphan processes — use a wrapper script:**
```bash
# port-forward with auto-cleanup on exit
trap 'kill $(jobs -p)' EXIT
kubectl port-forward svc/argocd-server -n argocd 8081:80 &
wait
```

### Missing Configuration
`.claude/launch.json` should use non-conflicting, high-range ports
(18081, 13000, 19090, etc.) to avoid clashing with common services
like Jenkins (8080), Grafana defaults (3000), etc.

---

## 6. Issue #5 — Preview Pane Cannot Render Services

### Description
Every `preview_screenshot` call timed out (30s) with a blank/black result.
Neither ArgoCD, Grafana, Prometheus, Sample App, nor Alertmanager would
render in the preview pane — even when `kubectl port-forward` showed active
`Handling connection` log entries confirming the proxy was alive.

### Root Cause
On **Windows with the Docker driver**, Minikube runs inside a Docker container
using WSL2 networking. `kubectl port-forward` binds to Windows localhost, but
the preview pane's embedded Chromium browser uses a different network stack path
that drops connections mid-stream (`wsasend` errors — Windows socket send failure).

The result: connections are established but data transfer is unstable, so the
browser hangs and never fully loads the page.

### Resolution Applied
Replaced all `kubectl port-forward` preview servers with a single **Node.js
HTTP server** (`server.js`) that:
1. Spawns all `kubectl port-forward` processes internally on high local ports
2. Serves a static HTML dashboard page on port **4000**
3. Contains direct links (`<a href="...">`) pointing to each service URL

The preview pane renders the static Node.js dashboard perfectly (native HTTP,
no proxy/tunnel issues), while users click through to the actual services
in their system browser where `kubectl port-forward` works reliably.

```bash
node server.js   # Starts dashboard on :4000
                 # Auto-starts port-forwards internally:
                 #   ArgoCD    → :18081
                 #   Grafana   → :13000
                 #   Prometheus→ :19090
                 #   Sample App→ :18888
                 #   Alertmgr  → :19093
```

### Alternate Steps

**Option A — minikube tunnel (best for Windows, requires admin):**
```powershell
# Run as Administrator in a separate terminal — keep it open
minikube tunnel
```
After the tunnel is running, all services are accessible via `localhost:<nodePort>`
directly — no port-forward needed at all.

```bash
# Then access via NodePorts directly:
# Grafana    → http://localhost:30030
# Prometheus → http://localhost:30090
# ArgoCD     → http://localhost:30088
```

**Option B — NodePort exposure (no tunnel needed, but requires minikube IP):**
```bash
MINIKUBE_IP=$(minikube ip)
# Access via: http://<MINIKUBE_IP>:<nodePort>
# e.g. Grafana: http://192.168.49.2:30030
```
> Only works from WSL2 terminal, not Windows browser without `minikube tunnel`.

**Option C — Ingress with hosts file (production-like):**
```bash
minikube addons enable ingress

# /etc/hosts (or C:\Windows\System32\drivers\etc\hosts)
192.168.49.2  argocd.local grafana.local prometheus.local app.local
```
Then access via `http://argocd.local`, `http://grafana.local`, etc.

---

## 7. Issue #6 — minikube service Assigns Random Ports

### Description
When `minikube service <name> --url` was used as the `runtimeExecutable` in
`.claude/launch.json`, Minikube assigned a **random ephemeral port** (e.g.,
`127.0.0.1:53710`) instead of the configured NodePort. The `port` field in
`launch.json` was wrong, so the preview pane connected to the wrong port
and received no response.

### Error
```
! Because you are using a Docker driver on windows, the terminal needs
  to be open to run it.
http://127.0.0.1:53710   ← random, not the NodePort configured in launch.json
```

### Root Cause
On Windows with the Docker driver, Minikube cannot expose NodePorts directly
on the host machine (because the cluster is inside a Docker container with
its own network namespace). Instead, `minikube service` creates an SSH
tunnel with a randomly assigned local port — which changes every run.

### Resolution Applied
Abandoned `minikube service` in favour of the Node.js dashboard approach
(Issue #5 resolution) which manages its own port assignments deterministically.

### Alternate Steps

**Option A — Parse minikube service URL dynamically:**
```bash
GRAFANA_URL=$(minikube service kube-prometheus-stack-grafana \
  -n monitoring --url 2>/dev/null | head -1)
echo "Grafana: $GRAFANA_URL"
# Open in browser automatically
start "$GRAFANA_URL"      # Windows
xdg-open "$GRAFANA_URL"   # Linux
open "$GRAFANA_URL"        # macOS
```

**Option B — Use minikube tunnel (makes NodePorts stable):**
```powershell
# After running: minikube tunnel (as Admin)
# NodePorts become stable on localhost:
# http://localhost:30030  ← Grafana
# http://localhost:30090  ← Prometheus
```

---

## 8. Issue #7 — kubectl port-forward wsasend Errors (Windows)

### Description
Grafana and other services showed `wsasend` errors in `kubectl port-forward`
logs, causing intermittent connection drops.

### Error
```
E0507 portforward.go:391] "Unhandled Error" err="error copying from remote
stream to local connection: readfrom tcp6 [::1]:3000->[::1]:54506: write
tcp6 [::1]:3000->[::1]:54506: wsasend: An established connection was
aborted by the software in your host machine."
```

### Root Cause
`wsasend` is a Windows Sockets API error (error code 10053 — WSAECONNABORTED).
It occurs when the Windows TCP stack aborts a connection — typically because:
- The receiving side closed before all data was read
- Windows Firewall or security software interrupted the connection
- Docker Desktop's virtual network adapter introduced latency causing timeout

### Resolution Applied
The Node.js dashboard (`server.js`) mitigates this by keeping port-forward
processes alive internally and automatically reconnecting on failure. For
direct browser access (outside the preview pane), the connections work
reliably despite the error log noise.

### Alternate Steps

**Option A — Suppress the errors, they're non-fatal:**
The `wsasend` errors appear in stderr but do not prevent the port-forward
from working for browser-based access. You can suppress them:
```bash
kubectl port-forward svc/grafana -n monitoring 3000:80 2>/dev/null
```

**Option B — Use a retry wrapper script:**
```bash
#!/usr/bin/env bash
# auto-restart port-forward on failure
while true; do
  kubectl port-forward svc/kube-prometheus-stack-grafana \
    -n monitoring 3000:80
  echo "Port-forward dropped, restarting in 2s..."
  sleep 2
done
```

**Option C — minikube tunnel eliminates the issue entirely:**
```powershell
minikube tunnel   # Run as Administrator
```

---

## 9. Issue #8 — No Git Repository for ArgoCD

### Description
After installing ArgoCD, the UI showed **zero applications**. The sample-app
was deployed directly via `kubectl apply` but was never registered with ArgoCD,
so ArgoCD had nothing to manage.

### Root Cause
ArgoCD requires a **Git repository URL** as its source of truth. The manifests
existed only on the local filesystem — ArgoCD cannot read the host filesystem
directly because the `argocd-repo-server` runs inside a Kubernetes pod.

The `apps/sample-app.yaml` Application manifest referenced
`https://github.com/YOUR_USERNAME/agro-cd.git` which was never updated
with a real repository URL.

### Resolution Applied
A local Git repository was set up and served over HTTP from the Windows host,
accessible to the Minikube pods via `host.docker.internal`:

```bash
# 1. Initialise git repo
cd "C:/Users/vivek/agro-cd"
git init
git add .
git commit -m "feat: initial GitOps stack setup"

# 2. Create a bare clone (required for HTTP serving)
cd "C:/Users/vivek"
git clone --bare agro-cd agro-cd.git

# 3. Start Node.js git HTTP server on :9419
node git-server.js
# → Serving at http://0.0.0.0:9419
# → ArgoCD URL: http://host.docker.internal:9419/agro-cd.git

# 4. Create ArgoCD Application pointing to local git server
kubectl apply -f - <<EOF
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: sample-app
  namespace: argocd
spec:
  source:
    repoURL: http://host.docker.internal:9419/agro-cd.git
    targetRevision: master
    path: manifests/sample-app
  destination:
    server: https://kubernetes.default.svc
    namespace: apps
  syncPolicy:
    automated:
      prune: true
      selfHeal: true
EOF
```

**To push subsequent changes:**
```bash
# Edit a manifest, commit, then update the bare clone
git add . && git commit -m "change"
git -C "C:/Users/vivek/agro-cd.git" fetch \
  "C:/Users/vivek/agro-cd" master:master

# ArgoCD auto-syncs within ~3 minutes, or force immediately:
kubectl patch application sample-app -n argocd \
  --type merge \
  -p '{"operation":{"initiatedBy":{"username":"admin"},
       "sync":{"revision":"HEAD"}}}'
```

### Alternate Steps

**Option A — Use GitHub / GitLab (production standard):**
```bash
# Push to GitHub
git remote add origin https://github.com/YOUR_USERNAME/agro-cd.git
git push -u origin master

# Update all app manifests
sed -i 's|YOUR_USERNAME|your-actual-username|g' apps/*.yaml

# Register private repo with ArgoCD (HTTPS + token)
kubectl create secret generic github-repo-secret \
  -n argocd \
  --from-literal=url=https://github.com/YOUR_USERNAME/agro-cd.git \
  --from-literal=username=git \
  --from-literal=password=<GITHUB_PAT>

kubectl label secret github-repo-secret \
  -n argocd \
  argocd.argoproj.io/secret-type=repository
```

**Option B — Use Gitea (self-hosted, inside Minikube):**
```bash
helm repo add gitea-charts https://dl.gitea.com/charts/
helm install gitea gitea-charts/gitea \
  --namespace gitea --create-namespace \
  --set service.http.type=NodePort \
  --set service.http.nodePort=30300

# Access at http://$(minikube ip):30300
# Create repo, push code, use internal URL for ArgoCD:
# http://gitea-http.gitea.svc.cluster.local:3000/admin/agro-cd.git
```

**Option C — Use SSH git daemon:**
```bash
# Start git daemon (Linux/macOS — use on WSL2 side)
git daemon --reuseaddr --export-all \
  --base-path=/home/user \
  --port=9418 &

# ArgoCD URL: git://host.docker.internal:9418/agro-cd
```

### Missing Configuration
`apps/sample-app.yaml`, `apps/monitoring.yaml`, and `apps/app-of-apps.yaml`
all contain `YOUR_USERNAME` placeholders. A setup script should replace these
automatically:

```bash
# scripts/00-configure-repo.sh
read -p "Enter your GitHub username (or press Enter for local git): " USERNAME
if [[ -n "$USERNAME" ]]; then
  sed -i "s|YOUR_USERNAME|${USERNAME}|g" apps/*.yaml
  git add apps/ && git commit -m "config: set repo URL to ${USERNAME}"
else
  # Use local git server
  LOCAL_URL="http://host.docker.internal:9419/agro-cd.git"
  sed -i "s|https://github.com/YOUR_USERNAME/agro-cd.git|${LOCAL_URL}|g" apps/*.yaml
fi
```

---

## 10. Issue #9 — Git Daemon Windows Path Failure

### Description
`git daemon` was attempted first as the Git server, but it consistently
failed with `access denied or repository not exported` regardless of the
`--base-path` and path configurations tried.

### Error
```
fatal: remote error: access denied or repository not exported: /agro-cd
fatal: remote error: access denied or repository not exported: /
```

### Root Cause
Git Bash on Windows uses POSIX path emulation (e.g., `C:\Users\vivek` becomes
`/c/Users/vivek`). The `git daemon` command does not correctly resolve Windows
drive-letter paths passed through Git Bash's POSIX layer, making the
`--base-path` argument unreliable.

Additionally, the `git-daemon-export-ok` marker file was not being found
due to the path resolution mismatch.

### Resolution Applied
Built a custom **Node.js git HTTP smart protocol server** (`C:\Users\vivek\git-server.js`)
that correctly handles Windows paths and implements the Git smart HTTP protocol:

```javascript
// Key: uses native Windows path directly — no POSIX translation issues
const GIT_DIR = "C:/Users/vivek/agro-cd.git";
const PORT    = 9419;

// Implements git-upload-pack smart HTTP endpoints:
// GET  /agro-cd.git/info/refs?service=git-upload-pack
// POST /agro-cd.git/git-upload-pack
```

Verified working from inside the cluster:
```bash
kubectl run git-test --image=alpine --restart=Never \
  --command -- sh -c \
  "apk add git -q && git ls-remote \
   http://host.docker.internal:9419/agro-cd.git HEAD"
# → e0d8a7a3fcb21fb2b23f903f120311a69e613701   HEAD ✔
```

### Alternate Steps

**Option A — Use WSL2 directly for git daemon:**
```bash
# Inside WSL2 terminal (not Git Bash)
git daemon --reuseaddr --export-all \
  --base-path=/mnt/c/Users/vivek \
  --verbose --port=9418 \
  /mnt/c/Users/vivek/agro-cd &

# WSL2 IP is reachable from Minikube Docker containers
WSL_IP=$(ip addr show eth0 | grep 'inet ' | awk '{print $2}' | cut -d/ -f1)
# ArgoCD URL: git://<WSL_IP>:9418/agro-cd
```

**Option B — Use a pre-built npm git server:**
```bash
npm install -g git-http-backend
# Then use it in a simple express/http server
```

---

## 11. Issue #10 — Kustomize Load Restriction (OutOfSync)

### Description
After registering `environments/dev` and `environments/prod` as ArgoCD
Application sources, the apps failed to sync because Kustomize blocked
access to manifest files located outside the source path.

### Error (from ArgoCD logs)
```
rpc error: code = Unknown desc = `git fetch` failed: ...
Load restricted: ... ../../manifests/sample-app/deployment.yaml
is not in current working directory
```

### Root Cause
Kustomize v4+ enforces `LoadRestrictions` by default — it refuses to load
files from directories **above** the root of the kustomization path.

The `environments/base/kustomization.yaml` referenced:
```yaml
resources:
  - ../../manifests/sample-app/deployment.yaml   # ❌ goes above environments/
```

When ArgoCD cloned the repo and ran `kustomize build environments/dev`,
Kustomize blocked access to `../../manifests/` because it is outside
the `environments/dev` tree.

### Resolution Applied

**Two-part fix:**

**Part 1 — Enable `LoadRestrictionsNone` in ArgoCD:**
```bash
kubectl patch configmap argocd-cm -n argocd \
  --type merge \
  -p '{"data":{"kustomize.buildOptions":"--load-restrictor LoadRestrictionsNone"}}'

kubectl rollout restart deployment/argocd-repo-server -n argocd
```

**Part 2 — Simplified base kustomization (removed cross-namespace resources):**
```yaml
# environments/base/kustomization.yaml — FIXED
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
  - ../../manifests/sample-app/deployment.yaml
  - ../../manifests/sample-app/service.yaml
  - ../../manifests/sample-app/hpa.yaml
  - ../../manifests/sample-app/poddisruptionbudget.yaml
  # Removed: namespaces.yaml, rbac, servicemonitor
  # (cross-namespace resources managed separately)
```

### Alternate Steps

**Option A — Restructure to avoid cross-directory references (recommended):**
```
environments/
├── base/
│   ├── kustomization.yaml
│   ├── deployment.yaml      ← copy manifests here, no ../../ needed
│   ├── service.yaml
│   └── hpa.yaml
├── dev/
│   └── kustomization.yaml
└── prod/
    └── kustomization.yaml
```

**Option B — Use Helm instead of Kustomize for environments:**
```yaml
spec:
  source:
    repoURL: http://host.docker.internal:9419/agro-cd.git
    path: helm/sample-app
    helm:
      valueFiles:
        - values-dev.yaml
```

---

## 12. Issue #11 — NodePort 30080 Conflict Across Environments

### Description
When deploying `sample-app-dev` and `sample-app-prod`, both Kustomize overlays
inherited the base `service.yaml` which declared `nodePort: 30080`. Since all
three environments (`apps`, `apps-dev`, `apps-prod`) tried to claim the same
NodePort on the single Minikube node, the second and third deployments failed.

### Error
```
Service "sample-app" is invalid: spec.ports[0].nodePort: Invalid value:
30080: provided port is already allocated
```

### Root Cause
Kubernetes NodePorts are **cluster-wide** — only one Service across all
namespaces can hold a given NodePort number. The base `service.yaml`
hardcoded `nodePort: 30080`, and the overlays did not override it.

### Resolution Applied
Added patches to dev and prod overlays to change the Service type to
`ClusterIP` (removing the NodePort entirely):

```yaml
# environments/dev/kustomization.yaml
patches:
  - patch: |-
      - op: replace
        path: /spec/type
        value: ClusterIP
      - op: remove
        path: /spec/ports/0/nodePort
    target:
      kind: Service
      name: sample-app
```

Dev and prod access their services via `kubectl port-forward` or the
internal cluster DNS — they don't need NodePort exposure.

### Alternate Steps

**Option A — Assign unique NodePorts per environment:**
```yaml
# dev patch
- patch: |-
    - op: replace
      path: /spec/ports/0/nodePort
      value: 30081        # dev
  target:
    kind: Service
    name: sample-app

# prod patch
- patch: |-
    - op: replace
      path: /spec/ports/0/nodePort
      value: 30082        # prod
  target:
    kind: Service
    name: sample-app
```

**Option B — Use LoadBalancer type with minikube tunnel:**
```yaml
spec:
  type: LoadBalancer
```
```bash
minikube tunnel   # assigns localhost:<port> per environment
```

---

## 13. Issue #12 — Environments Not Visible in ArgoCD UI

### Description
The ArgoCD UI only showed `sample-app` (the base app). The `dev` and `prod`
environments were missing entirely, even though the Kustomize overlays and
namespace YAML files existed in the repository.

### Root Cause
Three separate problems:
1. No ArgoCD `Application` CRDs existed for dev and prod — they were never applied
2. The `namespace:` field was stripped from dev/prod `kustomization.yaml` by a linter
3. Both overlays targeted the same `apps` namespace (no environment isolation)

### Resolution Applied

**1. Created dedicated namespaces:**
```bash
kubectl create namespace apps-dev
kubectl create namespace apps-prod
```

**2. Restored `namespace:` in both overlays:**
```yaml
# environments/dev/kustomization.yaml
namespace: apps-dev

# environments/prod/kustomization.yaml
namespace: apps-prod
```

**3. Created ArgoCD Application CRDs for both environments:**
```bash
kubectl apply -f - <<EOF
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: sample-app-dev
  namespace: argocd
  labels:
    environment: dev
spec:
  project: default
  source:
    repoURL: http://host.docker.internal:9419/agro-cd.git
    targetRevision: master
    path: environments/dev
  destination:
    server: https://kubernetes.default.svc
    namespace: apps-dev
  syncPolicy:
    automated:
      prune: true
      selfHeal: true
    syncOptions:
      - CreateNamespace=true
---
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: sample-app-prod
  namespace: argocd
  labels:
    environment: prod
spec:
  project: default
  source:
    repoURL: http://host.docker.internal:9419/agro-cd.git
    targetRevision: master
    path: environments/prod
  destination:
    server: https://kubernetes.default.svc
    namespace: apps-prod
  syncPolicy:
    automated:
      prune: true
      selfHeal: true
    syncOptions:
      - CreateNamespace=true
EOF
```

---

## 14. Missing Configurations Summary

| # | Component | Missing Config | Impact | Fix |
|---|-----------|---------------|--------|-----|
| 1 | Minikube start script | Dynamic memory detection | Fails on low-RAM machines | Auto-detect Docker Desktop memory |
| 2 | `apps/*.yaml` | `YOUR_USERNAME` placeholder | ArgoCD can't clone repo | Run `sed` replacement or setup script |
| 3 | `argocd-cmd-params-cm` | `server.insecure: true` | Black screen on HTTP access | Patch ConfigMap before first use |
| 4 | `argocd-cm` | `kustomize.buildOptions` missing | Kustomize load restriction errors | Add `--load-restrictor LoadRestrictionsNone` |
| 5 | `environments/dev` | `namespace: apps-dev` stripped | Deploys to wrong namespace | Restore namespace in kustomization.yaml |
| 6 | `environments/prod` | `namespace: apps-prod` stripped | Deploys to wrong namespace | Restore namespace in kustomization.yaml |
| 7 | `manifests/sample-app/service.yaml` | Hardcoded `nodePort: 30080` | Port conflict across envs | Patch or remove nodePort in overlays |
| 8 | `.claude/launch.json` | Wrong service names for monitoring | Port-forward fails | Use actual Helm release service names |
| 9 | `scripts/01-setup-minikube.sh` | No Windows Helm install path | Helm missing on Windows | Add winget/choco/manual install path |
| 10 | Git repo | No remote configured | ArgoCD has no source | Set up local git server or GitHub remote |
| 11 | ArgoCD Applications | Dev/Prod apps never applied | Environments missing from UI | Apply Application CRDs for each env |
| 12 | ArgoCD RBAC | `argocd-rbac-cm` not applied at install | No custom roles active | Apply RBAC early in setup |

---

## 15. Alternate Approaches

### A. Replace Local Git Server with GitHub Actions CI/CD

For a production GitOps pipeline, replace the local Node.js git server with
GitHub + GitHub Actions:

```yaml
# .github/workflows/gitops-sync.yml
name: GitOps — Update manifest on image build
on:
  push:
    branches: [main]
    paths: [src/**]

jobs:
  update-manifest:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4

      - name: Build & push image
        run: |
          docker build -t ghcr.io/${{ github.repository }}:${{ github.sha }} .
          docker push ghcr.io/${{ github.repository }}:${{ github.sha }}

      - name: Bump image tag in manifest
        run: |
          sed -i "s|image:.*|image: ghcr.io/${{ github.repository }}:${{ github.sha }}|" \
            manifests/sample-app/deployment.yaml
          git config user.email "ci@github.com"
          git config user.name "GitHub Actions"
          git commit -am "ci: bump to ${{ github.sha }}"
          git push
```

### B. Replace Kustomize with Helm for Environment Management

```
helm/
└── sample-app/
    ├── Chart.yaml
    ├── values.yaml          ← defaults
    ├── values-dev.yaml      ← dev overrides
    └── values-prod.yaml     ← prod overrides
```

```yaml
# ArgoCD Application using Helm
spec:
  source:
    path: helm/sample-app
    helm:
      valueFiles:
        - values-dev.yaml
      parameters:
        - name: replicaCount
          value: "1"
```

### C. Use ArgoCD App-of-Apps Pattern Properly

Instead of manually applying each Application CRD, use the App-of-Apps:

```bash
# One command bootstraps everything
kubectl apply -f apps/app-of-apps.yaml

# ArgoCD then reads apps/ directory from Git and creates:
# - sample-app
# - sample-app-dev
# - sample-app-prod
# - monitoring
# All automatically, from Git
```

### D. Use Gitea Inside Cluster (No External Dependency)

```bash
helm install gitea gitea-charts/gitea \
  --namespace gitea --create-namespace \
  --set gitea.admin.username=admin \
  --set gitea.admin.password=admin123 \
  --set service.http.type=ClusterIP

# Internal URL for ArgoCD (inside cluster):
# http://gitea-http.gitea.svc.cluster.local:3000/admin/agro-cd.git
```

---

## 16. Required Infrastructure Checklist

### Minimum Host Requirements

| Resource | Required | Notes |
|----------|----------|-------|
| CPU | 4 cores | 2 for Minikube, 2 for host |
| RAM | 8 GB total | 6 GB for Minikube, 2 GB for host |
| Disk | 40 GB free | Minikube disk + Docker images |
| OS | Windows 10/11 (WSL2) / Linux / macOS | |
| Docker Desktop | v24+ | WSL2 backend enabled |
| Internet | Required for initial setup | Image pulls, Helm charts |

### Required Software

| Tool | Version | Install |
|------|---------|---------|
| Minikube | ≥ 1.32 | `winget install Kubernetes.minikube` |
| kubectl | ≥ 1.28 | `winget install Kubernetes.kubectl` |
| Helm | ≥ 3.14 | `winget install Helm.Helm` |
| Git | ≥ 2.40 | `winget install Git.Git` |
| Node.js | ≥ 18 | `winget install OpenJS.NodeJS` |
| ArgoCD CLI | ≥ 2.10 | [GitHub Releases](https://github.com/argoproj/argo-cd/releases) |
| Docker Desktop | ≥ 4.25 | [docker.com](https://www.docker.com/products/docker-desktop/) |

### Required Kubernetes Resources

| Namespace | Resources | Purpose |
|-----------|-----------|---------|
| `argocd` | 7 Deployments + 1 StatefulSet | GitOps controller |
| `monitoring` | 3 Deployments + 2 StatefulSets + DaemonSet | Prometheus stack |
| `apps` | Deployment, Service, HPA, PDB | Base sample app |
| `apps-dev` | Deployment, Service, HPA, PDB, ConfigMap | Dev environment |
| `apps-prod` | Deployment, Service, HPA, PDB, ConfigMap | Prod environment |

### Required Ports (Host)

| Port | Service | Protocol |
|------|---------|---------|
| 4000 | GitOps Dashboard (Node.js) | HTTP |
| 9419 | Git HTTP Server (Node.js) | HTTP |
| 8081 | ArgoCD UI (port-forward) | HTTP |
| 13000 | Grafana (port-forward) | HTTP |
| 19090 | Prometheus (port-forward) | HTTP |
| 18888 | Sample App (port-forward) | HTTP |
| 19093 | Alertmanager (port-forward) | HTTP |

---

## 17. Final Working Architecture

```
GIT WORKFLOW
─────────────────────────────────────────────────────────────
Developer edits manifest
       │
       ▼
git commit + git push to bare clone (C:\Users\vivek\agro-cd.git)
       │
       ▼
Node.js git-server.js serves repo at http://host.docker.internal:9419
       │
       ▼
ArgoCD repo-server polls every 3 min → detects commit
       │
       ├─► sample-app      → apps      namespace (base, 2 replicas)
       ├─► sample-app-dev  → apps-dev  namespace (1 replica, debug)
       └─► sample-app-prod → apps-prod namespace (3 replicas, strict)

MONITORING WORKFLOW
─────────────────────────────────────────────────────────────
sample-app pods expose /metrics
       │
       ▼
ServiceMonitor CRD tells Prometheus to scrape :8080/metrics
       │
       ▼
Prometheus stores time-series data
       │
       ▼
Grafana reads Prometheus datasource → renders dashboards
       │
       ▼
PrometheusRule CRDs → Alertmanager fires alerts when thresholds exceeded

PREVIEW ACCESS
─────────────────────────────────────────────────────────────
Preview pane → http://localhost:4000 (Node.js dashboard)
                      │
           Click "Open → " links
                      │
       ┌──────────────┼──────────────┐
       ▼              ▼              ▼
http://localhost   localhost      localhost
    :18081          :13000         :19090
  (ArgoCD)        (Grafana)     (Prometheus)
```

---

*Report generated: 2026-05-07 | Stack: Minikube v1.38.1 · K8s v1.35.1 · ArgoCD · kube-prometheus-stack v65.3.1*
