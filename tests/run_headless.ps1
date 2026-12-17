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
    $template = Get-Content -LiteralPath (Join-Path $projectRoot 'tools/export_presets.template.cfg')
    $filters = @($template | Where-Object { $_ -match '^include_filter=' })
    if ($filters.Count -ne 3 -or @($filters | Where-Object { $_ -notlike '*data/balance/*' }).Count) {
        throw 'All three export presets must include the balance JSON files.'
    }
    $suites += @(
        @{ Name = 'Whitebox'; Arguments = @('res://tests/whitebox_headless.tscn') },
        @{ Name = 'Content'; Arguments = @('res://tests/content_headless.tscn') },
        @{ Name = 'SkillPresentation'; Arguments = @('res://tests/skill_presentation_headless.tscn') },
        @{ Name = 'SkillRuntime'; Arguments = @('res://tests/skill_runtime_headless.tscn') },
        @{ Name = 'SkillFlow'; Arguments = @('res://tests/skill_flow_headless.tscn') },
        @{ Name = 'V3MetaUi'; Arguments = @('res://tests/v3_meta_ui_headless.tscn'); Summary = 'V3MetaUiHeadless' },
        @{ Name = 'V3DualUnlock'; Arguments = @('res://tests/v3_dual_unlock_headless.tscn') }
    )
}

foreach ($suite in $suites) {
    $suiteArgs = $suite.Arguments
    $lines = @(& $Godot --headless --path $projectRoot @suiteArgs 2>&1)
    $engineExitCode = $LASTEXITCODE
    $lines | ForEach-Object { Write-Output $_ }
    $summaryPrefix = if ($suite.Summary) { $suite.Summary } else { "$($suite.Name) headless" }
    $summary = $lines | Select-String -Pattern "^$summaryPrefix`: [0-9]+ checks, 0 failures$"
    $errors = $lines | Select-String -Pattern '^\s*(SCRIPT ERROR|ERROR|FAIL):'
    if ($engineExitCode -ne 0 -or -not $summary -or $errors) {
        exit 1
    }
}
