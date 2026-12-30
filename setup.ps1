[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'scripts/windows/common.ps1')

Invoke-RasdTask -Root $PSScriptRoot -Action {
    Invoke-RasdNative -Command python -Arguments @('-m', 'pip', 'install', '-r', 'backend/requirements.txt')
    Invoke-RasdNative -Command python -Arguments @('-m', 'pip', 'install', '-r', 'evaluation/requirements.txt')
    Invoke-RasdNative -Command flutter -Arguments @('pub', 'get')
    Write-Host 'DEPENDENCIES READY' -ForegroundColor Green
}
