[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'scripts/windows/common.ps1')

Invoke-RasdTask -Root $PSScriptRoot -Action {
    Invoke-RasdNative -Command flutter -Arguments @('analyze')
    Write-Host 'ANALYSIS PASSED' -ForegroundColor Green
}
