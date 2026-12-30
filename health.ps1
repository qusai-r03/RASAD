[CmdletBinding()]
param(
    [ValidateNotNullOrEmpty()][string]$BaseUrl = 'https://rasd-backend-vlz7.onrender.com'
)

$ErrorActionPreference = 'Stop'
$BaseUrl = $BaseUrl.TrimEnd('/')

$health = Invoke-RestMethod -Uri "$BaseUrl/health" -TimeoutSec 120
if ($health.status -ne 'ok') {
    throw 'Backend health check did not return ok.'
}
Write-Host 'Backend health: OK' -ForegroundColor Green

$api = Invoke-RestMethod -Uri "$BaseUrl/openapi.json" -TimeoutSec 120
$requiredPaths = @(
    '/auth/session',
    '/ai/predict',
    '/reports/map',
    '/reports/route-check',
    '/me/saved-places',
    '/me/notifications',
    '/me/notification-settings',
    '/me/push-device'
)
$missing = @()
foreach ($path in $requiredPaths) {
    if ($api.paths.PSObject.Properties.Name -contains $path) {
        Write-Host "$path : present" -ForegroundColor Green
    } else {
        Write-Host "$path : MISSING" -ForegroundColor Red
        $missing += $path
    }
}
if ($missing.Count -gt 0) {
    throw ('Missing routes: ' + ($missing -join ', '))
}
Write-Host 'HEALTH AND ROUTE CHECKS PASSED' -ForegroundColor Green
Write-Host 'This checks API registration only, not authenticated operations or actual FCM delivery.'
