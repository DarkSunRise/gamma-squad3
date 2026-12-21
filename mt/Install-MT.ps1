param([string]$GammaRoot,[switch]$InstallBase,[switch]$NoLaunch,[string]$Destination)
$ErrorActionPreference='Stop'
[Console]::OutputEncoding=[Text.UTF8Encoding]::new($false)
$repo=Split-Path $PSScriptRoot
if (!$Destination) {$Destination=$repo}
$Destination=[IO.Path]::GetFullPath($Destination).TrimEnd('\')
$work="$Destination\build\mt"
$play="$work\Play-MT.cmd"
$exe="$work\Game\bin\AnomalyDX11AVX.exe"
try {
    if ($Destination.Length -gt 48 -or $Destination -notmatch '^[A-Za-z]:\\[A-Za-z0-9_\\.-]+$') {
        throw 'Нужна короткая папка без пробелов и кириллицы, например D:\S3MT.'
    }
    . "$repo\Squad.ps1"
    . "$PSScriptRoot\Dependencies.ps1"
    if (![Environment]::Is64BitProcess -or ![SquadDelta]::IsProcessorFeaturePresent(39)) {
        throw 'Нужны Windows x64 и процессор с поддержкой AVX.'
    }
    if (!(Get-Command curl.exe -ErrorAction SilentlyContinue)) {throw 'Нужен встроенный curl.exe из Windows 10 или 11.'}
    $update=Test-Path -LiteralPath "$work\Game"
    if (!$update -and !$GammaRoot -and !$InstallBase) {
        throw 'Откройте Squad3.exe и выберите папку установки.'
    }
    if ($update) {
        if (!(Test-Path -LiteralPath $exe) -or !(Test-Path -LiteralPath "$work\Game\gamedata\scripts\zcc_casual_coop.script") -or !(Test-Path -LiteralPath $play)) {
            throw 'В выбранной папке нет полной установки Squad3 MT.'
        }
        if (Get-Process AnomalyDX11AVX -ErrorAction SilentlyContinue | Where-Object Path -eq $exe) {
            throw 'Закройте игру перед обновлением.'
        }
    }
    $drive=[IO.DriveInfo]::new([IO.Path]::GetPathRoot($Destination))
    $links=$drive.DriveFormat -in 'NTFS','ReFS'
    $need=1GB
    $options=@{}
    if (!$update) {
        $need=8GB
        if (!$GammaRoot) {
            if (!$links) {throw 'Для установки выберите диск NTFS или ReFS.'}
            if (!(Test-Path -LiteralPath "$work\Base\.squad3\base.ok")) {
                $need=170GB
                if (Test-Path -LiteralPath "$work\Base") {
                    $used=(Get-ChildItem -LiteralPath "$work\Base" -File -Recurse -Force | Measure-Object Length -Sum).Sum
                    $need=[math]::Max(8GB,170GB-[long]$used)
                }
            }
            $options.InstallBase=$true
        } else {
            if ($InstallBase -or !(Test-Path -LiteralPath "$GammaRoot\MO2\mods") -or !(Test-Path -LiteralPath "$GammaRoot\Anomaly\db\files.db0")) {
                throw 'Укажите папку установленной GAMMA, где лежат Anomaly и MO2.'
            }
            $GammaRoot=(Resolve-Path -LiteralPath $GammaRoot).Path
            $options.GammaRoot=$GammaRoot
            if (!$links -or [IO.Path]::GetPathRoot($GammaRoot) -ne $drive.Name) {
                $need=87GB
                $options.CopyAssets=$true
            } else {
                Write-Host 'Крупные ресурсы будут общими с GAMMA. Не редактируйте их вручную.'
            }
        }
    }
    if ($drive.AvailableFreeSpace -lt $need) {
        throw "На диске $($drive.Name) нужно ещё $([math]::Ceiling(($need-$drive.AvailableFreeSpace)/1GB)) ГиБ свободного места."
    }
    $env:SQUAD_MT_ROOT=$Destination
    $env:SQUAD_MT_GAMMA=$GammaRoot
    $env:SQUAD_MT_ENGINE="$work\engine"
    $manifest=Get-Content -Raw -Encoding UTF8 -LiteralPath "$PSScriptRoot\runtime.json" | ConvertFrom-Json
    if (Test-Path -LiteralPath "$work\engine\_build\_stage") {
        $previous=Get-Content -LiteralPath "$work\engine\tree.sha256" -ErrorAction SilentlyContinue
        if (!$previous -and (Test-Path -LiteralPath "$Destination\mt\runtime.json")) {
            # The first ZIP stored the per-file hashes, without a tree ID.
            $legacy=Get-Content -LiteralPath "$Destination\mt\runtime.json" -Raw -Encoding UTF8 | ConvertFrom-Json
            $same=@($legacy.files.PSObject.Properties).Count -eq @($manifest.files.PSObject.Properties).Count
            foreach ($entry in $manifest.files.PSObject.Properties) {
                if (!$legacy.files.($entry.Name) -or $entry.Value[0] -ne $legacy.files.($entry.Name)[0]) {$same=$false; break}
            }
            if ($same) {$previous=$manifest.tree}
        }
        if ($previous -ne $manifest.tree) { $env:SQUAD_MT_ENGINE="$work\engine-$($manifest.tree.Substring(0,12))" }
    }
    Write-Host 'Проверяем компоненты Windows и локальные инструменты…'
    [void][IO.Directory]::CreateDirectory("$work\tools")
    Install-MtRuntimes "$work\tools"
    Initialize-Tools "$work\tools"
    Write-Host 'Проверяем движок xrRazom и файлы MT…'
    & "$PSScriptRoot\Stage-MT.ps1"
    if (!$?) {throw 'Не удалось подготовить движок MT.'}
    Set-Content -LiteralPath "$env:SQUAD_MT_ENGINE\tree.sha256" -Encoding ASCII -Value $manifest.tree
    if ($update) {
        Write-Host 'Проверяем файлы установленной игры…'
        & python.exe "$PSScriptRoot\update.py"
        if ($LASTEXITCODE) {throw 'Обновление не завершено. Проверьте журнал и повторите попытку.'}
    } else {
        Write-Host 'Подготавливаем отдельную игру…'
        & "$PSScriptRoot\Prepare.ps1" @options
        if (!$?) {throw 'Не удалось подготовить игру.'}
    }
    if (!(Test-Path -LiteralPath $exe) -or !(Test-Path -LiteralPath $play)) {throw 'Установка не завершена.'}
    Write-Host 'Игра готова.'
    if (!$NoLaunch) { & $play }
} catch {
    Write-Host "Установка остановлена. $($_.Exception.Message)"
    exit 1
}
