$ErrorActionPreference = 'Stop'
$results = [System.Collections.Generic.List[string]]::new()
Push-Location (Split-Path $PSScriptRoot -Parent)
try {
    $results.Add("===== WEEK 5+6 LOCAL VERIFICATION =====")
    $results.Add("Branch: $(git branch --show-current)")
    $results.Add("Commit: $(git rev-parse --short HEAD)")
    $python = Join-Path (Get-Location) 'backend\.venv\Scripts\python.exe'
    if (!(Test-Path -LiteralPath $python)) { throw 'Missing backend virtual environment' }

    function Invoke-RasdCheck([string]$label, [string]$program, [string[]]$arguments) {
        $ErrorActionPreference = 'Continue'
        $log = @(& $program @arguments 2>&1)
        $code = $LASTEXITCODE
        $results.Add("===== $label | exit $code =====")
        if ($code -ne 0) {
            $lines = $log | Select-Object -Last 20
        } else {
            $lines = $log | Select-Object -Last 3
        }
        foreach ($line in $lines) {
            $results.Add(("$line" -replace '\x1b\[[0-9;]*m','').Trim())
        }
        if ($code -ne 0) { throw "$label failed" }
    }

    Invoke-RasdCheck 'Flutter analysis' 'flutter' @('analyze','--no-pub')
    Invoke-RasdCheck 'Flutter tests' 'flutter' @('test','--no-pub','--reporter','expanded')
    foreach ($suite in @('backend.auth.test_recovery_session','backend.reports.test_prediction_submission','backend.reports.test_routes','backend.ai.test_ai_routes')) {
        Invoke-RasdCheck $suite $python @('-m','unittest',$suite)
    }
    $results.Add('PASS | Local checks completed')
} catch {
    $results.Add("STOP | $($_.Exception.Message)")
    throw
} finally {
    Pop-Location
    $summary = $results -join [Environment]::NewLine
    $summary
    Set-Clipboard -Value $summary
    Write-Host 'RESULTS COPIED TO CLIPBOARD' -ForegroundColor Green
}
