# Windows x64, PowerShell 5.1+, Python 3.11+, Git, VS 2026.
param([Parameter(Mandatory=$true)][string]$Sdk,[string]$Slim)
$ErrorActionPreference='Stop'
$repo=Split-Path $PSScriptRoot
. "$repo\Squad.ps1"
$pin=Get-Content "$PSScriptRoot\lock.json" -Raw | ConvertFrom-Json
$work="$repo\build\mt"
$engine="$work\engine"
if ($repo -notmatch '^[A-Za-z]:\\[A-Za-z0-9_\\.-]+$') { throw 'Use a short checkout path without spaces, e.g. D:\S3' }
Assert-Digest "$repo\versions.json" $pin.versions_sha256
Assert-Digest "$PSScriptRoot\steamworks164.patch" $pin.patch
$Sdk=(Resolve-Path -LiteralPath $Sdk).Path
Assert-Digest $Sdk $pin.sdk164
$vswhere="${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$msbuild=& $vswhere -prerelease -latest -products '*' -version '[18.0,19.0)' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -find 'MSBuild\**\Bin\amd64\MSBuild.exe' | Select-Object -First 1
if (!$msbuild) {throw 'Install VS 2026 C++ x64 with v145 and Windows SDK 10.0.26100.0.'}
[void][IO.Directory]::CreateDirectory("$work\logs")
function Invoke-SourceGit {
    & git -C $engine @args
    if ($LASTEXITCODE) {throw "Git failed: $args"}
}
if (!(Test-Path "$engine\.git")) {
    if (Test-Path $engine) {throw 'Use an empty build folder'}
    [void][IO.Directory]::CreateDirectory($engine)
    Invoke-SourceGit init
    Invoke-SourceGit config core.autocrlf true
    Invoke-SourceGit config core.longpaths true
    Invoke-SourceGit remote add origin https://github.com/Riabkov/xray-monolith-xrRazom.git
}
if ((Invoke-SourceGit remote get-url origin) -ne 'https://github.com/Riabkov/xray-monolith-xrRazom.git') {throw 'Unexpected engine remote'}
& git -C $engine rev-parse --verify --quiet HEAD | Out-Null
if ($LASTEXITCODE) {
    Invoke-SourceGit fetch --no-tags --depth=1 origin $pin.xrRazom
    Invoke-SourceGit checkout --detach $pin.xrRazom
}
if ((Invoke-SourceGit rev-parse HEAD) -ne $pin.xrRazom) {throw 'Engine commit mismatch'}
Invoke-SourceGit submodule update --init --recursive
if ((Invoke-SourceGit -C 'src/3rd party/optick-git' rev-parse HEAD) -ne $pin.optick) {throw 'Optick commit mismatch'}
$patch="$PSScriptRoot\steamworks164.patch"
if (!(Invoke-SourceGit status --porcelain --untracked-files=no)) { Invoke-SourceGit apply $patch }
& python "$PSScriptRoot\verify.py" source
if ($LASTEXITCODE) {throw 'Unexpected engine edits'}
& "$engine\tools\setup_steamworks.ps1" -Sdk $Sdk
if (!$Slim) {
    $Slim="$work\slim.zip"
    Get-Download 'https://github.com/Riabkov/xray-monolith-xrRazom/releases/download/v1.5/xrRazom-1.5-Slim.zip' $Slim $Lock.slim
}
Assert-Digest $Slim $Lock.slim
$zip=[IO.Compression.ZipFile]::OpenRead((Resolve-Path -LiteralPath $Slim).Path)
$gns="$engine\xrRazom\bin\GameNetworkingSockets.dll"
try {
    [IO.Compression.ZipFileExtensions]::ExtractToFile($zip.GetEntry('Anomaly/bin/GameNetworkingSockets.dll'),$gns,$true)
} finally { $zip.Dispose() }
Assert-Digest $gns $pin.gns
if (!(Test-Path "$engine\3rd party mods\xAGNA\gamedata")) { & "$engine\tools\fetch_mods.ps1" -Require xAGNA }
& python "$PSScriptRoot\verify.py" assets
if ($LASTEXITCODE) {throw 'Check xAGNA installation'}
$tag=$pin.xrRazom.Substring(0,10)
& $msbuild "$engine\src\engine.sln" /p:Configuration=DX11-AVX /p:Platform=x64 /p:WindowsTargetPlatformVersion=10.0.26100.0 /p:PlatformToolset=v145 "/p:XrrBuildTag=-local.$tag" /m:3 /p:CL_MPCount=10 /nologo /nodeReuse:false /v:m /clp:ErrorsOnly "/flp:logfile=$work\logs\compile.log;verbosity=normal"
if ($LASTEXITCODE) {throw 'MSBuild failed. Check build\mt\logs\compile.log'}
& "$engine\build.ps1" -NoDeploy -SkipBuild -Config DX11-AVX -Mod xrmpe
