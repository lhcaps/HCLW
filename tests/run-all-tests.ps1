$ErrorActionPreference = "Stop"

Write-Host "[tests] Running repo smoke checks..."
powershell -NoProfile -ExecutionPolicy Bypass -File "$PSScriptRoot/run-repo-checks.ps1"

Write-Host "[tests] Running Luau regression suite (W2-W8)..."
mise exec -- lune run tests/run-regression.luau
