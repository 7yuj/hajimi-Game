$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$blender = $env:BLENDER_EXE
if (-not $blender) {
    $pinned = Get-ChildItem -Path 'D:/6/*/tools/blender/blender-4.5.16-windows-x64/blender.exe' -File -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($pinned) {
        $blender = $pinned.FullName
    } else {
        $blender = (Get-Command blender -ErrorAction SilentlyContinue).Source
    }
}
if (-not $blender -or -not (Test-Path -LiteralPath $blender -PathType Leaf)) {
    throw 'Blender 4.5.16 not found. Set BLENDER_EXE to the full path.'
}
$versionOutput = @(& $blender --version)
if ($LASTEXITCODE -ne 0 -or -not ($versionOutput | Select-String -Pattern '^Blender 4\.5\.16(?:\s|$)')) {
    throw 'Asset export requires Blender 4.5.16.'
}

& $blender --background --factory-startup --python-exit-code 1 --python "$projectRoot/tools/blender_build_assets.py"
exit $LASTEXITCODE
