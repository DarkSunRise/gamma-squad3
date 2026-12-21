# Dot-source after Squad.ps1. These tools are local to the installer and its children.
function Initialize-Tools {
    param([Parameter(Mandatory=$true)][string]$ToolsRoot)
    $ErrorActionPreference='Stop'
    $root=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ToolsRoot)
    $python=Join-Path $root 'python-3.13.17'
    $seven=Join-Path $root '7zr-26.06'
    $archive=Join-Path $root 'python-3.13.17-embed-amd64.zip'
    foreach ($dir in $root,$python,$seven) {
        [void][IO.Directory]::CreateDirectory($dir)
        if ((Get-Item -LiteralPath $dir -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) {
            throw "Unexpected link in installer tools: $dir"
        }
    }

    Get-Download 'https://www.python.org/ftp/python/3.13.17/python-3.13.17-embed-amd64.zip' $archive '9e35319bffedab8b36ad44d8f377cb4f1733bcec257a0b6d04d94f01486ddb38'
    # Reduced standalone 7-Zip handles the LZMA2 Atmospherics archive only.
    # GAMMA CLI has its own full resources\7z.dll.
    Get-Download 'https://github.com/ip7z/7zip/releases/download/26.06/7zr.exe' "$seven\7z.exe" 'e80db2dad715a6c5adabe292d31ed54e11f4e9b99ca349827b50573b175891bc'

    # Compare against the pinned ZIP on every run. A partial extraction can
    # resume offline, without trusting a sentinel or an old Python executable.
    $zip=[IO.Compression.ZipFile]::OpenRead($archive)
    try {
        foreach ($entry in $zip.Entries) {
            if ($entry.Name -ne $entry.FullName -or !$entry.Name) {throw 'Unexpected Python ZIP layout'}
            if ($entry.Name -eq 'python313._pth') {continue}
            $dest=Join-Path $python $entry.Name
            $stream=$entry.Open()
            try { $expected=(Get-FileHash -InputStream $stream -Algorithm SHA256).Hash }
            finally { $stream.Dispose() }
            if ((Test-Path -LiteralPath $dest -PathType Leaf) -and (Get-FileHash -LiteralPath $dest).Hash -eq $expected) {continue}
            [IO.Compression.ZipFileExtensions]::ExtractToFile($entry,$dest,$true)
            Assert-Digest $dest $expected
        }
    } finally { $zip.Dispose() }

    # Keep isolated mode. The stdlib and packaged native extensions come first.
    # No current directory, system site-packages, PATH registry or PYTHONPATH.
    $pth="python313.zip`r`n.`r`n$PSScriptRoot`r`n"
    [IO.File]::WriteAllText("$python\python313._pth",$pth)
    $prefix="$python;$seven;"
    if (!$env:Path.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)) {
        $env:Path=$prefix+$env:Path
    }
}

function Install-MtRuntimes {
    param([Parameter(Mandatory=$true)][string]$Work)
    $ErrorActionPreference='Stop'
    if (![Environment]::Is64BitProcess) {throw 'Для установки требуется 64-разрядный PowerShell.'}
    $system=[Environment]::SystemDirectory
    $minimum=[version]'14.52.37025.0'
    $hasVc={
        foreach ($name in 'msvcp140.dll','vcruntime140.dll','vcruntime140_1.dll') {
            $file=Get-Item -LiteralPath "$system\$name" -ErrorAction SilentlyContinue
            if (!$file -or $file.VersionInfo.FileVersionRaw -lt $minimum) {return $false}
        }
        return $true
    }
    $hasDx={
        (Test-Path -LiteralPath "$system\d3dx9_43.dll" -PathType Leaf) -and
        (Test-Path -LiteralPath "$system\d3dx11_43.dll" -PathType Leaf)
    }
    $needVc=!(& $hasVc)
    $needDx=!(& $hasDx)
    if (!$needVc -and !$needDx) {return}
    $root=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Work)
    $dir=Join-Path $root ('runtimes-'+[guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($dir)

    if ($needVc) {
        Write-Host 'Установка Microsoft Visual C++ x64. Подтвердите запрос Windows.'
        # Microsoft updates the v14 permalink in place. Check publisher and version.
        $vc=Join-Path $dir 'vc_redist.x64.exe'
        Get-Download 'https://aka.ms/vc14/vc_redist.x64.exe' $vc
        Confirm-Microsoft $vc
        if ((Get-Item -LiteralPath $vc).VersionInfo.FileVersionRaw -lt $minimum) {
            throw "Нужен Microsoft Visual C++ x64 версии $minimum или новее."
        }
        $p=Start-Process -FilePath $vc -ArgumentList '/install /quiet /norestart' -WorkingDirectory $dir -WindowStyle Hidden -Verb RunAs -Wait -PassThru
        if ($p.ExitCode -eq 3010) {throw 'Перезагрузите Windows и повторите установку MT.'}
        if ($p.ExitCode -notin 0,1638 -or !(& $hasVc)) {
            throw "Не удалось установить Microsoft Visual C++ x64. Код $($p.ExitCode)."
        }
    }
    if ($needDx) {
        Write-Host 'Установка DirectX June 2010. Подтвердите запрос Windows.'
        $dx=Join-Path $dir 'directx_Jun2010_redist.exe'
        Get-Download 'https://download.microsoft.com/download/8/4/a/84a35bf1-dafe-4ae8-82af-ad2ae20b6b14/directx_Jun2010_redist.exe' $dx '053f76dcbb28802e23341b6a787e3b0791c0fa5c8d4d011b1044172dbf89c73b'
        Confirm-Microsoft $dx
        $unpack=Join-Path $dir 'DirectX'
        [void][IO.Directory]::CreateDirectory($unpack)
        $p=Start-Process -FilePath $dx -ArgumentList ('/Q /T:"'+$unpack+'"') -WorkingDirectory $dir -WindowStyle Hidden -Wait -PassThru
        if ($p.ExitCode) {throw "Ошибка распаковки DirectX. Код $($p.ExitCode)."}
        foreach ($name in 'DSETUP.dll','dsetup32.dll','DXSETUP.exe') {
            Confirm-Microsoft "$unpack\$name"
        }
        $p=Start-Process -FilePath "$unpack\DXSETUP.exe" -ArgumentList '/silent' -WorkingDirectory $unpack -WindowStyle Hidden -Verb RunAs -Wait -PassThru
        if ($p.ExitCode -eq 3010) {throw 'Перезагрузите Windows и повторите установку MT.'}
        if ($p.ExitCode -or !(& $hasDx)) {throw "Не удалось установить DirectX. Код $($p.ExitCode)."}
    }
}
