param([string]$Destination)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
. "$PSScriptRoot\Squad.ps1"
if (![Environment]::Is64BitProcess -or ![SquadDelta]::IsProcessorFeaturePresent(39)) {
    throw 'Windows x64 and a processor with AVX are required.'
}
if (!(Get-Command curl.exe -ErrorAction SilentlyContinue)) {throw 'Update Windows to get curl.exe'}
Write-Host 'Squad3 | GAMMA 0.9.5.1 + Anomaly 1.5.3 + xrRazom 1.5'
Write-Host 'Close the game and MO2. Choose a new short local path, e.g. D:\Squad3.'
if (!$Destination) { $Destination = Read-Host 'Install folder (Enter for C:\Squad3)' }
if (!$Destination) { $Destination = 'C:\Squad3' }
if ($Destination -notmatch '^[A-Za-z]:\\[A-Za-z0-9_-]+(\\[A-Za-z0-9_-]+)*\\?$' -or $Destination.Length -gt 48) {
    throw 'Use a short path such as D:\Games\Squad3, no spaces or special characters.'
}
$root = [IO.Path]::GetFullPath($Destination).TrimEnd('\')
$work = "$root\.squad3"
$marker = "$work\install-v1"
if (Test-Path -LiteralPath "$work\installed.ok") {
    Write-Host "Already installed. Run $root\Play-GAMMA-Coop.cmd"
    exit 0
}
if (Test-Path -LiteralPath $root) {
    if (!(Test-Path -LiteralPath $marker) -and (Get-ChildItem -LiteralPath $root -Force | Select-Object -First 1)) {
        throw 'Folder is not empty. Choose a new folder. Existing installations are left alone.'
    }
}
$free = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($root)).AvailableFreeSpace
if (!(Test-Path $marker) -and $free -lt 105GB) {
    throw "Allow 105 GiB free for a new installation. This disk has $([Math]::Floor($free / 1GB)) GiB."
}
[void][IO.Directory]::CreateDirectory($work)
Set-Content -LiteralPath $marker -Encoding ASCII -Value 'Squad3-v1'
$guard = [IO.File]::Open("$work\lock",'OpenOrCreate','ReadWrite','None')
try {
    Write-Host '1/3 Checking Microsoft runtimes...'
    Install-Runtimes $work
    if (!(Test-Path "$work\base.ok")) {
        Write-Host '2/3 Installing GAMMA from upstream. This can take hours.'
        Initialize-Gamma $root
        Install-Gamma $root
    }
    Write-Host '3/3 Applying Squad3 to the pinned xrRazom and GAMMA versions...'
    Install-Squad $root
    Write-Host "Ready! Start $root\Play-GAMMA-Coop.cmd" -ForegroundColor Green
} finally {
    $guard.Dispose()
}
