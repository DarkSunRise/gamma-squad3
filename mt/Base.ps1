# Keep both graphics archives used by prepare.py. The v1 CLI path uses --minimal.
function Install-MtBase([string]$Root) {
    $private="$Root\.squad3"
    [void][IO.Directory]::CreateDirectory($private)
    if (Test-Path -LiteralPath "$private\base.ok") {return}
    Initialize-Gamma $Root
    foreach ($name in 'modlist.txt','modpack_maker_list.txt') {
        Assert-Digest "$Source\lists\$name" $Lock.lists.$name
    }
    # The downloader wants its downloads linked to the cache. It would make a symbolic link, for which Windows asks for an
    # administrator, and it gives up when nobody answers. It accepts a junction, and anybody may create one.
    $downloads="$Root\MO2\downloads"
    if (!(Test-Path -LiteralPath $downloads)) {
        foreach ($folder in "$Root\MO2","$private\cache") { [void][IO.Directory]::CreateDirectory($folder) }
        [void](New-Item -ItemType Junction -Path $downloads -Value "$private\cache")
    }
    $options=@('full-install','--use-anomaly-mirror','--use-git-repo-mirror',
        '--mod-pack-maker-path',"$Source\lists\modpack_maker_list.txt",
        '--mod-list-path',"$Source\lists\modlist.txt")
    if (Test-Path -LiteralPath "$Root\MO2\resume.txt") { $options+='--resume' }
    & "$private\cli\stalker-gamma.exe" @options
    if ($LASTEXITCODE) {throw 'GAMMA download failed. Repeat installation in the same folder to resume.'}
    foreach ($name in 'MO2\ModOrganizer.exe','Anomaly\bin\AnomalyDX11AVX.exe','Anomaly\db\files.db0','Anomaly\appdata\user.ltx') {
        if (!(Test-Path -LiteralPath "$Root\$name")) {throw "GAMMA installation incomplete: $name"}
    }
    Set-Content -LiteralPath "$private\base.ok" -Encoding ASCII -Value '0.9.5.1'
}
