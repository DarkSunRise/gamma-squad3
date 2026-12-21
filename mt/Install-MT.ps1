param([string]$GammaRoot,[switch]$InstallBase,[switch]$NoLaunch)
$ErrorActionPreference='Stop'
$repo=Split-Path $PSScriptRoot
$work="$repo\build\mt"
$play="$work\Play-MT.cmd"
$exe="$work\Game\bin\AnomalyDX11AVX.exe"

try {
    Write-Host 'GAMMA Squad3 MT  |  Протокол 162'
    if ($repo.Length -gt 48 -or $repo -notmatch '^[A-Za-z]:\\[A-Za-z0-9_\\.-]+$') {
        throw 'Распакуйте архив в короткую папку без пробелов и кириллицы, например D:\S3MT.'
    }
    if (!(Test-Path -LiteralPath "$work\Game")) {
        if ($GammaRoot -and $InstallBase) {throw 'Выберите один источник GAMMA.'}
        if (!$GammaRoot -and !$InstallBase) {
            if ($NoLaunch) {throw 'Укажите -GammaRoot с путём к GAMMA или -InstallBase для загрузки.'}
            Write-Host '1. Использовать установленную GAMMA 0.9.5.1 с кэшем модов.'
            Write-Host '2. Скачать GAMMA с нуля в эту папку или продолжить загрузку (около 155 ГиБ).'
            switch (Read-Host 'Выберите 1 или 2, Enter для выхода') {
                '1' { $GammaRoot=(Read-Host 'Папка с Anomaly и MO2').Trim().Trim('"') }
                '2' { $InstallBase=$true }
                default { return }
            }
        }
        . "$repo\Squad.ps1"
        if (![Environment]::Is64BitProcess -or ![SquadDelta]::IsProcessorFeaturePresent(39)) {
            throw 'Нужны Windows x64 и процессор с поддержкой AVX.'
        }
        if (!(Get-Command curl.exe -ErrorAction SilentlyContinue)) {throw 'Нужен curl.exe из Windows 10 или 11.'}
        if (!(Get-Command python.exe -ErrorAction SilentlyContinue)) {throw 'Установите Python 3.11 или новее с опцией Add Python to PATH.'}
        & python.exe -c 'import sys; sys.exit(sys.version_info < (3,11))'
        if ($LASTEXITCODE) {throw 'Установите Python 3.11 или новее и проверьте PATH.'}
        if (!(Get-Command 7z.exe -ErrorAction SilentlyContinue)) { $env:Path+=";$env:ProgramFiles\7-Zip" }
        if (!(Get-Command 7z.exe -ErrorAction SilentlyContinue)) {throw 'Установите 7-Zip с сайта 7-zip.org.'}

        $drive=[IO.DriveInfo]::new([IO.Path]::GetPathRoot($repo))
        $links=$drive.DriveFormat -in 'NTFS','ReFS'
        $need=8GB
        $options=@{}
        if ($InstallBase) {
            if (!$links) {throw 'Для загрузки GAMMA распакуйте архив на диск NTFS или ReFS с поддержкой жёстких ссылок.'}
            if (!(Test-Path -LiteralPath "$work\Base\.squad3\base.ok")) {
                $need=155GB
                if (Test-Path -LiteralPath "$work\Base") {
                    $used=(Get-ChildItem -LiteralPath "$work\Base" -File -Recurse -Force | Measure-Object Length -Sum).Sum
                    $need=[math]::Max(8GB,155GB-[long]$used)
                }
            }
            $options.InstallBase=$true
        } else {
            if (!$GammaRoot -or !(Test-Path -LiteralPath "$GammaRoot\MO2\mods") -or
                !(Test-Path -LiteralPath "$GammaRoot\Anomaly\db\files.db0")) {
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
        if ($drive.AvailableFreeSpace -lt $need) {
            throw "На диске $($drive.Name) нужно ещё $([math]::Ceiling(($need-$drive.AvailableFreeSpace)/1GB)) ГиБ свободного места."
        }
        $env:SQUAD_MT_GAMMA=$GammaRoot
        Write-Host 'Подготовка движка и файлов MT...'
        & "$PSScriptRoot\Stage-MT.ps1"
        if (!$?) {throw 'Не удалось подготовить движок MT.'}
        Write-Host 'Подготовка отдельной игры...'
        & "$PSScriptRoot\Prepare.ps1" @options
        if (!$?) {throw 'Не удалось подготовить игру.'}
    }
    if (!(Test-Path -LiteralPath $exe -PathType Leaf) -or !(Test-Path -LiteralPath $play -PathType Leaf)) {
        throw 'Обнаружена неполная установка. Сохраните папку Game и распакуйте сборку в новую папку.'
    }
    Write-Host "Игра готова. Для запуска откройте $play"
    if (!$NoLaunch) { & $play }
} catch {
    Write-Host "Установка остановлена. $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
