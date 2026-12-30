# Shared Windows PowerShell 5.1 / PowerShell 7 helpers.

function Invoke-RasdTask {
    param(
        [Parameter(Mandatory = $true)][string]$Root,
        [Parameter(Mandatory = $true)][scriptblock]$Action
    )

    Push-Location -LiteralPath $Root
    try {
        & $Action
    } finally {
        Pop-Location
    }
}

function Invoke-RasdNative {
    param(
        [Parameter(Mandatory = $true)][string]$Command,
        [Parameter(Mandatory = $true)][string[]]$Arguments
    )

    if (-not (Get-Command $Command -ErrorAction SilentlyContinue)) {
        throw "$Command is not installed or not on PATH."
    }

    & $Command @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$Command failed with exit code $LASTEXITCODE."
    }
}

function Get-RasdRunFlags {
    param([switch]$EnableFcm)

    '--dart-define=ENABLE_CITY_ARCHITECTURE=true'
    '--dart-define=ENABLE_ROUTE_CHECK=true'
    '--dart-define=ENABLE_HOSTED_ROUTING=true'
    '--dart-define=ENABLE_AI_PREDICTION=true'
    if ($EnableFcm) {
        '--dart-define=ENABLE_FCM=true'
    }
}
