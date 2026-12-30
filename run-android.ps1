[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][string]$DeviceId,
    [switch]$EnableFcm
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'scripts/windows/common.ps1')

Invoke-RasdTask -Root $PSScriptRoot -Action {
    if ($EnableFcm) {
        Write-Warning 'FCM requires a compatible Android device and an enabled, configured backend. Real push delivery is not yet verified.'
    }
    $flags = Get-RasdRunFlags -EnableFcm:$EnableFcm
    Invoke-RasdNative -Command flutter -Arguments (@('run', '-d', $DeviceId) + $flags)
}
