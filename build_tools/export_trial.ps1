# Trial build (APK arm64 + Windows EXE) for one version: replaces the per-version export-hospital-*.ps1 copies.
#   powershell -File build_tools/export_trial.ps1 -Version 2.1.3 -Code 57
#   powershell -File build_tools/export_trial.ps1 -Version 2.1.3 -Code 57 -Targets Android
# Built with the release templates (scripts run about 5 % faster, no debugger inside); -DebugTemplate gives the old kind.
# The toolchain (Godot console exe, export templates, JDK, Android SDK, test keystore) stays in .godot/apk-work.
# The project is mirrored into a staging folder (files deleted from the project disappear there too), patched
# for the trial flavour (version, package id, label, own user folder) and exported from there.
param(
    [Parameter(Mandatory = $true)][ValidatePattern('^\d+\.\d+\.\d+$')][string]$Version,
    [Parameter(Mandatory = $true)][ValidateRange(1, 2100000000)][int]$Code,
    [ValidateSet('Android', 'Windows')][string[]]$Targets = @('Android', 'Windows'),
    [switch]$DebugTemplate,
    [string]$Toolchain = '',
    [string]$OutDir = ''
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
if (-not $Toolchain) { $Toolchain = Join-Path $root '.godot/apk-work' }
$Toolchain = (Resolve-Path $Toolchain).Path
if (-not $OutDir) { $OutDir = Join-Path $Toolchain "candidate-$Version" }
$OutDir = (New-Item -Force -ItemType Directory $OutDir).FullName
$stage = Join-Path $Toolchain 'trial-source'
$logs = (New-Item -Force -ItemType Directory (Join-Path $OutDir 'logs')).FullName
$exe = Join-Path $Toolchain 'Godot_v4.7.2-stable_win64_console.exe'
$name = "KarachunHospital3D-$Version-trial"
$kind = if ($DebugTemplate) { 'debug' } else { 'release' }
$androidTemplate = Join-Path $Toolchain $(if ($DebugTemplate) { 'android_debug.apk' } else { 'release-4.7.2/android_release.apk' })
$windowsTemplate = Join-Path $Toolchain $(if ($DebugTemplate) { 'windows_debug_x86_64.exe' } else { 'release-4.7.2/windows_release_x86_64.exe' })
foreach ($need in @($exe, $androidTemplate, $windowsTemplate)) {
    if (-not (Test-Path -LiteralPath $need)) { throw "Missing toolchain file: $need" }
}

# /MIR keeps the staging copy identical to the project; /XD also protects the staging .godot import cache.
robocopy $root $stage /MIR /XJ /XD .git .godot .claude dist docs keys .agents .codex .aws export_templates /R:1 /W:1 /NJH /NJS /NDL /NFL /NP
if ($LASTEXITCODE -ge 8) { throw "Project copy failed ($LASTEXITCODE)" }

$presets = [IO.File]::ReadAllText((Join-Path $root 'export_presets.cfg'))
$androidAt = $presets.IndexOf('[preset.1]')
$presets = [regex]::Replace($presets, ('(?m)^custom_template/' + $kind + '=".*"'), [Text.RegularExpressions.MatchEvaluator]{
    param($m)
    $template = if ($m.Index -lt $androidAt) { $androidTemplate } else { $windowsTemplate }
    'custom_template/' + $kind + '="' + $template.Replace('\', '/') + '"'
})
$presets = [regex]::Replace($presets, '(?m)^version/code=\d+', "version/code=$Code")
$presets = [regex]::Replace($presets, '(?m)^version/name=".*"', "version/name=`"$Version-trial`"")
$presets = [regex]::Replace($presets, '(?m)^application/(file|product)_version=".*"', "application/`$1_version=`"$Version.$Code`"")
$presets = $presets.Replace('package/unique_name="com.hohotun.karachun.godot"', 'package/unique_name="com.hohotun.karachun.godot.trial"')
$presets = $presets.Replace('package/name="Больница Карачун 3D"', 'package/name="Карачун 3D Тест"')
[IO.File]::WriteAllText((Join-Path $stage 'export_presets.cfg'), $presets)
$project = [IO.File]::ReadAllText((Join-Path $root 'project.godot'))
$project = $project.Replace('[application]', "[application]`nconfig/use_custom_user_dir=true`nconfig/custom_user_dir_name=`"KarachunHospital3D-Trial`"")
[IO.File]::WriteAllText((Join-Path $stage 'project.godot'), $project)

$env:APPDATA = Join-Path $Toolchain 'android-profile'
$env:JAVA_HOME = Join-Path $Toolchain 'java/jdk-17.0.21.1+2'
$env:ANDROID_HOME = Join-Path $Toolchain 'sdk'
$env:GODOT_ANDROID_KEYSTORE_DEBUG_PATH = Join-Path $Toolchain 'karachun-test.keystore'
$env:GODOT_ANDROID_KEYSTORE_DEBUG_USER = 'androiddebugkey'
$env:GODOT_ANDROID_KEYSTORE_DEBUG_PASSWORD = 'android'
# the same test key for both kinds: a new trial build installs over an old one and keeps its saves
$env:GODOT_ANDROID_KEYSTORE_RELEASE_PATH = $env:GODOT_ANDROID_KEYSTORE_DEBUG_PATH
$env:GODOT_ANDROID_KEYSTORE_RELEASE_USER = $env:GODOT_ANDROID_KEYSTORE_DEBUG_USER
$env:GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD = $env:GODOT_ANDROID_KEYSTORE_DEBUG_PASSWORD

function Invoke-Godot([string]$Log, [string[]]$GodotArgs) {
    # a mere warning on stderr would stop the script here: only the exit code counts
    $ErrorActionPreference = 'Continue'
    & $exe --headless --path $stage @GodotArgs *> (Join-Path $logs $Log)
    $ErrorActionPreference = 'Stop'
    if ($LASTEXITCODE -ne 0) { Get-Content (Join-Path $logs $Log) -Tail 30; throw "Godot $($GodotArgs -join ' ') failed" }
}

Invoke-Godot 'import.txt' @('--import')
if ($Targets -contains 'Windows') {
    $win = Join-Path $OutDir "$name-win64.exe"
    Invoke-Godot 'export-win.txt' @("--export-$kind", 'Windows', $win)
    if (-not (Test-Path -LiteralPath $win)) { throw 'Windows export produced no file' }
    Get-Item -LiteralPath $win | Select-Object Name, Length
}
if ($Targets -contains 'Android') {
    $raw = Join-Path $OutDir "$name-raw.apk"
    $normalized = Join-Path $OutDir "$name-normalized.apk"
    $apk = Join-Path $OutDir "$name-arm64.apk"
    Invoke-Godot 'export-apk.txt' @("--export-$kind", 'Android', $raw)
    if (-not (Test-Path -LiteralPath $raw)) { throw 'Android export produced no file' }
    python (Join-Path $PSScriptRoot 'normalize_test_apk.py') $raw $normalized $androidTemplate
    if ($LASTEXITCODE -ne 0) { throw 'APK manifest normalization failed' }
    $bin = Join-Path $env:ANDROID_HOME 'build-tools/35.0.1'
    & (Join-Path $bin 'zipalign.exe') -f -P 16 4 $normalized $apk
    if ($LASTEXITCODE -ne 0) { throw 'APK alignment failed' }
    & (Join-Path $env:JAVA_HOME 'bin/java.exe') -jar (Join-Path $bin 'lib/apksigner.jar') sign --ks $env:GODOT_ANDROID_KEYSTORE_DEBUG_PATH --ks-pass pass:android --ks-key-alias androiddebugkey --v4-signing-enabled false $apk
    if ($LASTEXITCODE -ne 0) { throw 'APK signing failed' }
    Remove-Item -LiteralPath $raw, "$raw.idsig", $normalized -ErrorAction SilentlyContinue
    Get-Item -LiteralPath $apk | Select-Object Name, Length
}
