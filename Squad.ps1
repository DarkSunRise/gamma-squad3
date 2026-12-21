# Windows PowerShell 5.1. Use only the bundled, version-pinned data files.
$Source = $PSScriptRoot
$Lock = Get-Content -LiteralPath "$Source\versions.json" -Raw -Encoding UTF8 | ConvertFrom-Json
Add-Type -AssemblyName System.IO.Compression.FileSystem
if (-not ('SquadDelta' -as [type])) {
    Add-Type -TypeDefinition @'
using System.Runtime.InteropServices;
public static class SquadDelta {
    [DllImport("msdelta.dll", CharSet=CharSet.Unicode, SetLastError=true, ExactSpelling=true)]
    public static extern bool ApplyDeltaW(long flags, string original, string patch, string result);
    [DllImport("kernel32.dll")]
    public static extern bool IsProcessorFeaturePresent(uint feature);
}
'@
}

function Assert-Digest($File, $Expected) {
    if (!$Expected -or (Get-FileHash -LiteralPath $File -Algorithm SHA256).Hash -ne $Expected) {
        throw "SHA256 mismatch: $File. Check version before continuing."
    }
}

function Get-Download($Url, $File, $Digest) {
    if ((Test-Path -LiteralPath $File) -and $Digest) {
        if ((Get-FileHash -LiteralPath $File).Hash -eq $Digest) {return}
    }
    Write-Host "Downloading $Url"
    & curl.exe -fL --proto '=https' --proto-redir '=https' --retry 4 --connect-timeout 30 -o "$File.part" $Url
    if ($LASTEXITCODE) {throw "Download failed: $Url"}
    if ($Digest) { Assert-Digest "$File.part" $Digest }
    Move-Item -LiteralPath "$File.part" -Destination $File -Force
}

function Confirm-Microsoft($File) {
    $sig = Get-AuthenticodeSignature -LiteralPath $File
    if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notmatch '(^|, )O=Microsoft Corporation(,|$)') {
        throw "Cannot validate Microsoft signature: $File"
    }
}

function Install-Runtimes($Work) {
    $system = [Environment]::SystemDirectory
    if (!(Test-Path "$system\vcruntime140_1.dll") -or !(Test-Path "$system\msvcp140.dll")) {
        $vc = "$Work\vc_redist.x64.exe"
        Get-Download 'https://aka.ms/vs/17/release/vc_redist.x64.exe' $vc
        Confirm-Microsoft $vc
        $result = Start-Process -FilePath $vc -ArgumentList '/install /passive /norestart' -Wait -PassThru
        if ($result.ExitCode -eq 3010) {throw 'Restart Windows, then run Install.cmd again.'}
        if ($result.ExitCode -notin 0,1638) {throw "Visual C++ installer returned $($result.ExitCode)"}
    }
    if (!(Test-Path "$system\d3dx11_43.dll") -or !(Test-Path "$system\d3dx9_43.dll")) {
        $dx = "$Work\directx_Jun2010_redist.exe"
        Get-Download 'https://download.microsoft.com/download/8/4/a/84a35bf1-dafe-4ae8-82af-ad2ae20b6b14/directx_Jun2010_redist.exe' $dx
        Confirm-Microsoft $dx
        $dir = "$Work\dx-" + [guid]::NewGuid().ToString('N')
        [void][IO.Directory]::CreateDirectory($dir)
        $result = Start-Process -FilePath $dx -ArgumentList "/Q /T:$dir" -Wait -PassThru
        if ($result.ExitCode) {throw 'DirectX extraction failed'}
        $result = Start-Process -FilePath "$dir\DXSETUP.exe" -Wait -PassThru
        if ($result.ExitCode) {throw "DirectX installer returned $($result.ExitCode)"}
    }
    foreach ($dll in 'd3dx11_43.dll','d3dx9_43.dll','msvcp140.dll','vcruntime140_1.dll') {
        if (!(Test-Path -LiteralPath "$system\$dll")) {throw "Missing Microsoft runtime: $dll"}
    }
}

function Initialize-Gamma($Root) {
    $work = "$Root\.squad3"
    $env:STALKER_GAMMA_APPDATA = "$work\config"
    $cli = "$work\cli\stalker-gamma.exe"
    $archive = "$work\cli.zip"
    Get-Download 'https://github.com/FaithBeam/stalker-gamma-cli/releases/download/1.52.0/stalker-gamma%2Bwin.x64.zip' $archive $Lock.cli
    if (!(Test-Path "$work\cli")) {
        $unpack = "$work\unpack-" + [guid]::NewGuid().ToString('N')
        [IO.Compression.ZipFile]::ExtractToDirectory($archive,$unpack)
        Move-Item -LiteralPath $unpack -Destination "$work\cli"
    }
    if (!(Test-Path "$work\config\settings.json")) {
        $cmd = @('config','create','--name','squad3','--anomaly',"$Root\Anomaly",
            '--gamma',"$Root\MO2",'--cache',"$work\cache",
            '--gamma-setup-repo-branch',$Lock.git.'gamma_setup.git',
            '--stalker-gamma-repo-branch',$Lock.git.'Stalker_GAMMA.git',
            '--gamma-large-files-repo-branch',$Lock.git.'gamma_large_files_v2.git',
            '--teivaz-anomaly-gunslinger-repo-branch',$Lock.git.'teivaz_anomaly_gunslinger.git')
        & $cli @cmd
        if ($LASTEXITCODE) {throw 'Cannot create private GAMMA CLI profile'}
    }
}

function Install-Gamma($Root) {
    $work = "$Root\.squad3"
    foreach ($name in 'modlist.txt','modpack_maker_list.txt') {
        Assert-Digest "$Source\lists\$name" $Lock.lists.$name
    }
    $cmd = @('full-install','--minimal','--use-anomaly-mirror','--use-git-repo-mirror',
        '--mod-pack-maker-path',"$Source\lists\modpack_maker_list.txt",
        '--mod-list-path',"$Source\lists\modlist.txt")
    if (Test-Path "$Root\MO2\resume.txt") { $cmd += '--resume' }
    & "$work\cli\stalker-gamma.exe" @cmd
    if ($LASTEXITCODE) {throw 'GAMMA download failed. Re-run Install.cmd with the same folder.'}
    if (!(Test-Path "$Root\MO2\ModOrganizer.exe") -or !(Test-Path "$Root\Anomaly\bin\AnomalyDX11AVX.exe")) {
        throw 'GAMMA installation incomplete'
    }
    Set-Content -LiteralPath "$work\base.ok" -Encoding ASCII -Value '0.9.5.1'
}

function Restore-PatchedFile($Record,$Original,$Target) {
    $patch = Join-Path $Source $Record.patch
    Assert-Digest $Original $Record.before
    Assert-Digest $patch $Record.sha256
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($Target))
    if (![SquadDelta]::ApplyDeltaW(0,$Original,$patch,$Target)) {
        throw "Windows could not apply $patch, error $([Runtime.InteropServices.Marshal]::GetLastWin32Error())"
    }
    Assert-Digest $Target $Record.after
}

function Install-Squad($Root) {
    $work = "$Root\.squad3"
    $game = "$Root\Anomaly"
    $mo = "$Root\MO2"
    $archive = "$work\slim.zip"
    Get-Download 'https://github.com/Riabkov/xray-monolith-xrRazom/releases/download/v1.5/xrRazom-1.5-Slim.zip' $archive $Lock.slim
    $slim = "$work\slim"
    if (!(Test-Path $slim)) {
        $unpack = "$work\unpack-" + [guid]::NewGuid().ToString('N')
        [IO.Compression.ZipFile]::ExtractToDirectory($archive,$unpack)
        Move-Item -LiteralPath $unpack -Destination $slim
    }
    $stage = "$work\patch-" + [guid]::NewGuid().ToString('N')
    Restore-PatchedFile $Lock.engine "$slim\Anomaly\bin\AnomalyDX11AVX.exe" "$stage\AnomalyDX11AVX.exe"
    foreach ($item in $Lock.overrides) {
        Restore-PatchedFile $item (Join-Path "$mo\mods" $item.source) (Join-Path "$stage\coop" $item.target)
    }
    $xrr = "$mo\mods\xrRazom 1.5 local"
    $coop = "$mo\mods\Squad3 Casual Coop"
    $profile = "$mo\profiles\Squad3"
    foreach ($dir in $xrr,$coop,$profile,"$game\appdata") {
        [void][IO.Directory]::CreateDirectory($dir)
    }
    foreach ($file in 'GameNetworkingSockets.dll','steam_api64.dll','steam_appid.txt') {
        Copy-Item -LiteralPath "$slim\Anomaly\bin\$file" -Destination "$game\bin" -Force
    }
    Copy-Item -LiteralPath "$slim\Anomaly\bin\licenses" -Destination "$game\bin" -Recurse -Force
    Copy-Item -LiteralPath "$Source\changes\X-Ray-License.txt" -Destination "$game\bin\licenses" -Force
    Copy-Item -LiteralPath "$slim\Anomaly\gamedata" -Destination $game -Recurse -Force
    Copy-Item -LiteralPath "$stage\AnomalyDX11AVX.exe" -Destination "$game\bin" -Force
    Assert-Digest "$game\bin\AnomalyDX11AVX.exe" $Lock.engine.after
    Copy-Item -LiteralPath "$slim\gamedata" -Destination $xrr -Recurse -Force
    Copy-Item -LiteralPath "$slim\gamma\gamedata" -Destination $xrr -Recurse -Force
    # Match the line endings of the host's v1.5 Windows checkout without recoding XML.
    $bytes = [Text.Encoding]::GetEncoding(28591)
    foreach ($rel in (Get-Content -LiteralPath "$Source\lists\crlf.txt" -Encoding UTF8)) {
        $file = Join-Path $xrr $rel
        $body = $bytes.GetString([IO.File]::ReadAllBytes($file))
        [IO.File]::WriteAllBytes($file,$bytes.GetBytes(($body -replace '\r?\n',[Environment]::NewLine)))
    }
    Copy-Item -LiteralPath "$stage\coop\gamedata" -Destination $coop -Recurse -Force
    Copy-Item -LiteralPath "$Source\coop\gamedata" -Destination $coop -Recurse -Force
    Copy-Item -LiteralPath "$mo\profiles\G.A.M.M.A\settings.txt" -Destination $profile -Force
    Copy-Item -LiteralPath "$Source\profile\modlist.txt" -Destination $profile -Force
    $user = "$game\appdata\user.ltx"
    if (!(Test-Path $user)) {throw 'GAMMA did not create appdata\user.ltx'}
    if (!(Select-String -LiteralPath $user -Pattern '^xrr_player_name ' -Quiet)) {
        $nick = 'Stalker_' + [guid]::NewGuid().ToString('N').Substring(0,8)
        $options = @('',"xrr_player_name $nick",'xrr_host_session off','xrr_host_steam off',
            'xrr_host_lan_port 27015','xrr_max_players 4','xrr_friendly_fire off',
            'xrr_allow_peer_save_load off','xrr_rescue on','xrr_rescue_medkit on','xrr_party_fast_travel on','')
        [IO.File]::AppendAllText($user,($options -join [Environment]::NewLine),[Text.Encoding]::ASCII)
    }
    Copy-Item -LiteralPath "$Source\Play-GAMMA-Coop.cmd" -Destination $Root -Force
    Copy-Item -LiteralPath "$Source\PLAY-RU.txt" -Destination $Root -Force
    [void][IO.Directory]::CreateDirectory("$work\ui")
    foreach ($name in 'Launcher.ps1','Sync.ps1','Squad.ps1','versions.json','VPN.ps1') {
        Copy-Item -LiteralPath "$Source\$name" -Destination "$work\ui" -Force
    }
    Copy-Item -LiteralPath "$Source\Squad3.cmd" -Destination $Root -Force
    Set-Content -LiteralPath "$work\installed.ok" -Encoding ASCII -Value $Lock.engine.after
}
