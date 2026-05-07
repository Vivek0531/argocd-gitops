#!/usr/bin/env bash
# =============================================================================
# Script 06 — Apply the dev Kustomize overlay using kustomize and kubectl.
# =============================================================================
set -euo pipefail

if command -v kustomize >/dev/null 2>&1; then
  KUSTOMIZE_CMD=(kustomize build)
elif command -v kubectl >/dev/null 2>&1 && kubectl kustomize --help >/dev/null 2>&1; then
  KUSTOMIZE_CMD=(kubectl kustomize)
else
  echo "[ERROR] kustomize is required. Install it with 'winget install kustomize' or use kubectl 1.18+ with kustomize support."
  exit 1
fi

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DEV_DIR="${ROOT_DIR}/environments/dev"

"${KUSTOMIZE_CMD[@]}" "${DEV_DIR}" --load_restrictor LoadRestrictionsNone | kubectl apply -f -
