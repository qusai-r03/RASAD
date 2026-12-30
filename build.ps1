[CmdletBinding()]
param(
    [ValidateSet('web', 'apk')][string]$Target = 'web',
    [switch]$EnableFcm
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'scripts/windows/common.ps1')

Invoke-RasdTask -Root $PSScriptRoot -Action {
    if ($EnableFcm -and $Target -ne 'apk') {
        throw 'FCM is only supported by this script for Android builds.'
    }
    if ($EnableFcm) {
        Write-Warning 'FCM also requires an enabled, configured backend and Android acceptance testing.'
    }
    $flags = Get-RasdRunFlags -EnableFcm:$EnableFcm
    Invoke-RasdNative -Command flutter -Arguments (@('build', $Target) + $flags)
    if ($Target -eq 'web') {
        Write-Host 'Build output: build/web'
    } else {
        Write-Host 'APK output: build/app/outputs/flutter-apk'
    }
}
