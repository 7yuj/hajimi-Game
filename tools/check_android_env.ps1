$ErrorActionPreference = 'Continue'
$projectRoot = Split-Path -Parent $PSScriptRoot
$report = [ordered]@{}

$godot = 'C:\Users\25355\AppData\Local\Microsoft\WinGet\Packages\GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe\Godot_v4.7.2-stable_win64_console.exe'
$report['godot_4_7_2'] = (Test-Path $godot)

$blender = Get-ChildItem -Path 'D:\6' -Filter 'blender.exe' -Recurse -Depth 5 -ErrorAction SilentlyContinue | Select-Object -ExpandProperty FullName -First 1
$report['blender_4_5_16'] = if ($blender) { $blender } else { 'NOT_FOUND' }

$localTpl = Join-Path $projectRoot 'build\export_templates\4.7.2.stable\android_debug.apk'
$roamingTpl = Join-Path $env:APPDATA 'Godot\export_templates\4.7.2.stable\android_debug.apk'
$report['templates_local'] = (Test-Path $localTpl)
$report['templates_appdata'] = (Test-Path $roamingTpl)

$javaCmd = Get-Command java -ErrorAction SilentlyContinue
$report['java'] = if ($javaCmd) { $javaCmd.Source } else { 'MISSING' }

$sdk = @($env:ANDROID_HOME, $env:ANDROID_SDK_ROOT, "$env:LOCALAPPDATA\Android\Sdk") | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
$report['android_sdk'] = if ($sdk) { $sdk } else { 'MISSING' }

$adb = Get-Command adb -ErrorAction SilentlyContinue
$report['adb'] = if ($adb) { (& adb devices 2>&1 | Out-String).Trim() } else { 'MISSING' }

$report | ConvertTo-Json -Depth 2
