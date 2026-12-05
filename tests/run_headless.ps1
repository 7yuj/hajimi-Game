param(
    [Parameter(Mandatory = $true)]
    [string]$Godot,
    [switch]$Full
)

$projectRoot = Split-Path -Parent $PSScriptRoot
$suites = @(
    @{ Name = 'Core'; Arguments = @('--script', 'res://tests/core_headless.gd') }
)
if ($Full) {
    $suites += @(
        @{ Name = 'Whitebox'; Arguments = @('res://tests/whitebox_headless.tscn') },
        @{ Name = 'Content'; Arguments = @('res://tests/content_headless.tscn') }
    )
}

foreach ($suite in $suites) {
    $suiteArgs = $suite.Arguments
    $lines = @(& $Godot --headless --path $projectRoot @suiteArgs 2>&1)
    $engineExitCode = $LASTEXITCODE
    $lines | ForEach-Object { Write-Output $_ }
    $summary = $lines | Select-String -Pattern "^$($suite.Name) headless: [0-9]+ checks, 0 failures$"
    $errors = $lines | Select-String -Pattern '^\s*(SCRIPT ERROR|ERROR|FAIL):'
    if ($engineExitCode -ne 0 -or -not $summary -or $errors) {
        exit 1
    }
}
