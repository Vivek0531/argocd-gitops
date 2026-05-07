<#
.SYNOPSIS
Applies the dev overlay using kubectl kustomize from PowerShell.
#>

Write-Host "[INFO] Applying dev overlay via kubectl..."

if (-not (Get-Command kubectl -ErrorAction SilentlyContinue)) {
    Write-Error "kubectl is required. Install Kubernetes CLI and ensure it is on PATH."
    exit 1
}

$rootDir = Split-Path -Parent $PSScriptRoot
$devDir = Join-Path $rootDir "..\environments\dev"

kubectl kustomize "$devDir" --load_restrictor LoadRestrictionsNone | kubectl apply -f -
