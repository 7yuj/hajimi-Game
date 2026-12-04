param(
    [Parameter(Mandatory = $true)]
    [string]$Godot
)

$projectRoot = Split-Path -Parent $PSScriptRoot
$lines = @(& $Godot --headless --path $projectRoot --script res://tests/core_headless.gd 2>&1)
$engineExitCode = $LASTEXITCODE
$lines | ForEach-Object { Write-Output $_ }
$summary = $lines | Select-String -Pattern '^Core headless: [0-9]+ checks, 0 failures$'
$errors = $lines | Select-String -Pattern '^\s*(SCRIPT ERROR|ERROR|FAIL):'
if ($engineExitCode -ne 0 -or -not $summary -or $errors) {
    exit 1
}
