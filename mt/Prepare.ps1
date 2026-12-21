# Create a NEW portable game. Existing GAMMA roots are input only.
param([string]$GammaRoot,[switch]$InstallBase,[switch]$CopyAssets)
$ErrorActionPreference='Stop'
$repo=Split-Path $PSScriptRoot
. "$repo\Squad.ps1"
$pin=Get-Content "$PSScriptRoot\lock.json" -Raw | ConvertFrom-Json
$work="$repo\build\mt"
if ($env:SQUAD_MT_ROOT) {$work="$env:SQUAD_MT_ROOT\build\mt"}
$engine=if ($env:SQUAD_MT_ENGINE) {$env:SQUAD_MT_ENGINE} else {"$work\engine"}
Assert-Digest "$repo\versions.json" $pin.versions_sha256
Assert-Digest "$repo\profile\modlist.txt" $pin.profile
if (Test-Path "$work\Game") { throw 'Game already exists. Keep saves and build in a separate checkout.' }
if (!(Test-Path "$engine\_build\_stage\Anomaly\bin\AnomalyDX11AVX.exe")) { throw 'Run mt\Build.ps1 first' }
if ($InstallBase) {
    if ($GammaRoot) { throw 'Use -InstallBase or -GammaRoot.' }
    $GammaRoot="$work\Base"
    . "$PSScriptRoot\Base.ps1"
    if (!$env:SQUAD_MT_ROOT) {
        . "$PSScriptRoot\Dependencies.ps1"
        [void][IO.Directory]::CreateDirectory("$work\tools")
        Install-MtRuntimes "$work\tools"
    }
    Install-MtBase $GammaRoot
}
if (!$GammaRoot) { $GammaRoot="$work\Base" }
$GammaRoot=(Resolve-Path -LiteralPath $GammaRoot).Path
$overlay="$work\overlay"
foreach ($item in $Lock.overrides) {
    if ($item.target -like 'gamedata/shaders/*') {continue}
    $dst=Join-Path $overlay $item.target
    if (Test-Path -LiteralPath $dst) { Assert-Digest $dst $item.after }
    else { Restore-PatchedFile $item (Join-Path "$GammaRoot\MO2\mods" $item.source) $dst }
}
$flags=@()
if ($CopyAssets) { $flags+='--copy' }
& python "$PSScriptRoot\prepare.py" game --gamma $GammaRoot @flags
if ($LASTEXITCODE) {throw 'Failed to prepare Game. See the error above.'}
Copy-Item "$PSScriptRoot\Play-MT.cmd" "$work\Play-MT.cmd"
Write-Host "Ready: $work\Play-MT.cmd"
