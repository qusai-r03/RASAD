[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'scripts/windows/common.ps1')

Invoke-RasdTask -Root $PSScriptRoot -Action {
    Write-Host '=== Backend unit tests ===' -ForegroundColor Cyan
    Invoke-RasdNative -Command python -Arguments @('-m', 'unittest', 'discover', '-s', 'backend', '-p', 'test_*.py')

    Write-Host '=== AI evaluation tooling tests ===' -ForegroundColor Cyan
    Invoke-RasdNative -Command python -Arguments @('-m', 'unittest', 'discover', '-s', 'evaluation/tests', '-v')

    Write-Host '=== Flutter analysis ===' -ForegroundColor Cyan
    Invoke-RasdNative -Command flutter -Arguments @('analyze')

    Write-Host '=== Flutter tests ===' -ForegroundColor Cyan
    Invoke-RasdNative -Command flutter -Arguments @('test', '--no-pub', '--dart-define=ENABLE_CITY_ARCHITECTURE=true', '--dart-define=ENABLE_ROUTE_CHECK=true')

    Write-Host 'ALL CHECKS PASSED' -ForegroundColor Green
}
