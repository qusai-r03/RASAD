[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'scripts/windows/common.ps1')

Invoke-RasdTask -Root $PSScriptRoot -Action {
    Invoke-RasdNative -Command flutter -Arguments (@('run', '-d', 'chrome', '--web-port=7357') + (Get-RasdRunFlags))
}
