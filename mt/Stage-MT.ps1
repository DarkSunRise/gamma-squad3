$ErrorActionPreference='Stop'
. "$(Split-Path $PSScriptRoot)\Squad.ps1"
$work="$Source\build\mt"
if ($env:SQUAD_MT_ROOT) { $work="$env:SQUAD_MT_ROOT\build\mt" }
$runtime="$PSScriptRoot\runtime.json"
if (!(Test-Path -LiteralPath $runtime)) {throw 'Use the Squad3-MT player ZIP from Releases. Source checkouts require Build.ps1.'}
$manifest=Get-Content -Raw -Encoding UTF8 -LiteralPath $runtime | ConvertFrom-Json
$pin=Get-Content -Raw -LiteralPath "$PSScriptRoot\lock.json" | ConvertFrom-Json
Assert-Digest "$Source\versions.json" $pin.versions_sha256
if ($pin.xrRazom -ne $manifest.commit) {throw 'Wrong MT revision'}
[void][IO.Directory]::CreateDirectory($work)
$slim="$work\slim.zip"
if ($env:SQUAD_MT_GAMMA) {
    $cache=Join-Path $env:SQUAD_MT_GAMMA '.squad3\slim.zip'
    if ((Test-Path -LiteralPath $cache) -and (Get-FileHash -LiteralPath $cache).Hash -eq $Lock.slim) { $slim=$cache }
}
$src="$work\xrRazom.zip"
if (!$env:SQUAD_MT_ENGINE) {$env:SQUAD_MT_ENGINE="$work\engine"}
if (!(Test-Path -LiteralPath "$env:SQUAD_MT_ENGINE\_build\_stage")) {
    Get-Download 'https://github.com/Riabkov/xray-monolith-xrRazom/releases/download/v1.5/xrRazom-1.5-Slim.zip' $slim $Lock.slim
    Get-Download "https://codeload.github.com/Riabkov/xray-monolith-xrRazom/zip/$($pin.xrRazom)" $src $manifest.source
}
& python.exe "$PSScriptRoot\stage.py" $slim $src
if ($LASTEXITCODE) {throw 'MT file verification failed.'}
