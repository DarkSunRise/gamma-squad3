param([Parameter(Mandatory)][string]$Destination,
      [ValidatePattern('^[0-9a-f]{40}$')][string]$Revision,
      [switch]$Apply, [string]$Report)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
. "$PSScriptRoot\Squad.ps1"
$root=(Get-Item -LiteralPath $Destination).FullName.TrimEnd('\')
$work="$root\.squad3"
$portable=Test-Path -LiteralPath "$root\Squad3-default.ltx"
$game=if ($portable) {$root} else {"$root\Anomaly"}
$mod=if ($portable) {$root} else {"$root\MO2\mods\Squad3 Casual Coop"}
$plugin='gamedata\scripts\zcc_casual_coop.script'
if (!(Test-Path -LiteralPath "$mod\$plugin") -and !(Test-Path "$work\installed.ok") -and !(Test-Path "$work\sync.json")) {
    throw 'Select an installed GAMMA Squad3 folder.'
}
if (!(Test-Path -LiteralPath "$game\bin\AnomalyDX11AVX.exe") -or
    (!$portable -and !(Test-Path -LiteralPath "$root\MO2\profiles\Squad3\modlist.txt"))) {
    throw 'This is not a complete Squad3 installation.'
}
function Assert-LocalPath([string]$Path) {
    $current=[IO.Path]::GetFullPath($Path)
    if (!$current.StartsWith("$root\",[StringComparison]::OrdinalIgnoreCase)) {throw "Invalid destination $Path"}
    while ($current -and $current -ne $root) {
        if ((Test-Path -LiteralPath $current) -and ((Get-Item -Force -LiteralPath $current).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw "Linked update target: $current"
        }
        $current=[IO.Path]::GetDirectoryName($current)
    }
}
function Get-BlobId([string]$Path) {
    if (!(Test-Path -LiteralPath $Path -PathType Leaf)) {return ''}
    $data=[IO.File]::ReadAllBytes($Path)
    if ($Path -match '\.(ps1|cmd)$') {
        # GitHub ZIP exports CRLF for these scripts. Git stores LF in the blob.
        $bytes=[Text.Encoding]::GetEncoding(28591)
        $data=$bytes.GetBytes(($bytes.GetString($data) -replace '\r\n',([string][char]10)))
    }
    $head=[Text.Encoding]::ASCII.GetBytes('blob '+$data.Length+[char]0)
    $git=[Security.Cryptography.SHA1]::Create()
    try {
        [void]$git.TransformBlock($head,0,$head.Length,$head,0)
        [void]$git.TransformFinalBlock($data,0,$data.Length)
        return [BitConverter]::ToString($git.Hash).Replace('-','').ToLowerInvariant()
    } finally { $git.Dispose() }
}
function Get-RemoteFile($Url,$File) {
    & curl.exe -fsSL --proto '=https' --proto-redir '=https' --connect-timeout 15 --max-time 120 --retry 2 -o $File $Url
    if ($LASTEXITCODE) {throw "GitHub unavailable ($LASTEXITCODE). Check your internet connection or retry later."}
}
function Get-PlayerTag {
    # Protocol 153 uses v1.x.y only. Publishing a branch, tag or prerelease
    # must never change the game selected by the launcher.
    $file="$work\releases.json"
    Assert-LocalPath $file
    $best=$null
    $tag='launcher-153-bootstrap'
    $page=1
    do {
        Get-RemoteFile "https://api.github.com/repos/DarkSunRise/gamma-squad3/releases?per_page=100&page=$page" $file
        $json=Get-Content -Raw -Encoding UTF8 -LiteralPath $file
        if ($json -notmatch '^\s*\[') {throw 'Expected a GitHub release list'}
        $rows=ConvertFrom-Json -InputObject $json
        $count=0
        foreach ($row in $rows) {
            $count++
            if ($row.draft -or $row.prerelease -or $row.tag_name -cnotmatch '^v1\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\z') {continue}
            $version=[version]$row.tag_name.Substring(1)
            if (!$best -or $version -gt $best) {
                $best=$version
                $tag=$row.tag_name
            }
        }
        $page++
    } while ($count -eq 100)
    return $tag
}
function Get-Payload($Name) {
    $entry=$tree[$Name]
    if (!$entry -or $entry.sha -notmatch '^[a-f0-9]{40}$') {throw "Missing Git file: $Name"}
    $local=Join-Path $Source $Name
    if ((Get-BlobId $local) -eq $entry.sha) {return $local}
    $cache="$work\objects\$($entry.sha)"
    Assert-LocalPath $cache
    if ((Get-BlobId $cache) -ne $entry.sha) {
        $part="$work\objects\$($entry.sha).part"
        Assert-LocalPath $part
        Get-RemoteFile "https://raw.githubusercontent.com/DarkSunRise/gamma-squad3/$Revision/$Name" $part
        if ((Get-BlobId $part) -ne $entry.sha) {throw "Git blob mismatch: $Name"}
        if ([IO.File]::Exists($cache)) {
            [IO.File]::Replace($part,$cache,"$work\objects\bad-"+[guid]::NewGuid().ToString('N'))
        } else {[IO.File]::Move($part,$cache)}
    }
    return $cache
}
function Add-Change($Name,$Target,$Delta=$null,$Base='') {
    Assert-LocalPath $Target
    $entry=$tree[$Name]
    if (!$entry) {throw "Missing update file: $Name"}
    if ($Delta) {
        if ((Test-Path -LiteralPath $Target) -and (Get-FileHash -LiteralPath $Target).Hash -eq $Delta.after) {return}
        if (!(Test-Path -LiteralPath $Base)) {throw "Original file needed for $Name. Install this build in a new folder."}
        Assert-Digest $Base $Delta.before
    } elseif ((Get-BlobId $Target) -eq $entry.sha) {return}
    $needed=0
    if ((Get-BlobId (Join-Path $Source $Name)) -ne $entry.sha -and
        (Get-BlobId "$work\objects\$($entry.sha)") -ne $entry.sha) {$needed=$entry.size}
    $changes.Add([pscustomobject]@{name=$Name;target=$Target;delta=$Delta;base=$Base;bytes=$needed})
}
function Test-GameClosed {
    if (Get-Process -Name ModOrganizer,AnomalyDX11AVX -ErrorAction SilentlyContinue) {
        throw 'Close Anomaly and Mod Organizer 2 before updating.'
    }
}
function Write-Result($Result) {
    $text=$Result | ConvertTo-Json -Compress -Depth 4
    if ($Report) {[IO.File]::WriteAllText($Report,$text)}
    Write-Output $text
}
Assert-LocalPath "$work\objects"
Assert-LocalPath "$work\lock"
[void][IO.Directory]::CreateDirectory("$work\objects")
$guard=[IO.File]::Open("$work\lock",'OpenOrCreate','ReadWrite','None')
try {
    $stage="$work\update-"+[guid]::NewGuid().ToString('N')
    $ref=Get-PlayerTag
    Assert-LocalPath "$work\tree.json"
    Get-RemoteFile "https://api.github.com/repos/DarkSunRise/gamma-squad3/git/trees/${ref}?recursive=1" "$work\tree.json"
    $listing=Get-Content -Raw -Encoding UTF8 -LiteralPath "$work\tree.json" | ConvertFrom-Json
    if ($listing.truncated -or $listing.sha -notmatch '^[a-f0-9]{40}$') {throw 'Incomplete Git tree'}
    if ($Revision -and $Revision -ne $listing.sha) {throw 'Release changed. Check for updates again.'}
    $Revision=$listing.sha
    $tree=@{}
    foreach ($row in $listing.tree) {if ($row.type -eq 'blob') {$tree[$row.path]=$row}}
    $new=Get-Content -Raw -Encoding UTF8 -LiteralPath (Get-Payload 'versions.json') | ConvertFrom-Json
    if (Test-Path -LiteralPath "$work\ui\versions.json") {
        $Lock=Get-Content -Raw -Encoding UTF8 -LiteralPath "$work\ui\versions.json" | ConvertFrom-Json
    }
    foreach ($key in 'Stalker_GAMMA.git','gamma_setup.git','gamma_large_files_v2.git','teivaz_anomaly_gunslinger.git') {
        if ($new.git.$key -ne $Lock.git.$key) {throw 'GAMMA base changed. A separate fresh installation is required.'}
    }
    if ($new.slim -ne $Lock.slim -or $new.lists.'modpack_maker_list.txt' -ne $Lock.lists.'modpack_maker_list.txt' -or
        $new.lists.'modlist.txt' -ne $Lock.lists.'modlist.txt') {throw 'Base mods changed. Use a fresh folder.'}
    $changes=New-Object 'System.Collections.Generic.List[object]'
    $ui="$work\ui"
    foreach ($name in 'Launcher.ps1','Sync.ps1','Squad.ps1','versions.json','VPN.ps1') {
        Add-Change $name "$ui\$name"
    }
    Add-Change 'Squad3.cmd' "$root\Squad3.cmd"
    Add-Change 'PLAY-RU.txt' "$root\PLAY-RU.txt"
    $profile='62241f31ef7871c27c68b64a94ef11a1fd577b85'
    $mcm='91092e8f920b85a9a8aeb7d2d8a5f49636a571ffc63505fca97d2bbd96391036'
    $lastFiles=@{}
    if (Test-Path "$work\sync.json") {
        $state=Get-Content -LiteralPath "$work\sync.json" -Raw -Encoding UTF8 | ConvertFrom-Json
        $profile=$state.profile
        $mcm=$state.mcm
        foreach ($prop in $state.files.psobject.Properties) {$lastFiles[$prop.Name]=$prop.Value}
    }
    if ($tree['profile/modlist.txt'].sha -ne $profile) {
        if ($portable) {throw 'MO2 profile changed. A new portable build is required.'}
        Add-Change 'profile/modlist.txt' "$root\MO2\profiles\Squad3\modlist.txt"
    }
    if (!$portable) {Add-Change 'Play-GAMMA-Coop.cmd' "$root\Play-GAMMA-Coop.cmd"}
    $files=@{}
    $allowed='^coop/gamedata/(scripts|configs|shaders)/([a-zA-Z0-9_-]+/)*[a-zA-Z0-9_.-]+\.(script|xml|ltx|s)$'
    foreach ($name in ($tree.Keys | Sort-Object)) {
        if (!$name.StartsWith('coop/')) {continue}
        if ($name -notmatch $allowed) {throw "Unsupported mod path: $name"}
        $files[$name]=$tree[$name].sha
        Add-Change $name (Join-Path $mod $name.Substring(5))
    }
    if (!$files.ContainsKey('coop/gamedata/scripts/zcc_casual_coop.script')) {throw 'Incomplete co-op mod'}
    foreach ($name in $lastFiles.Keys) {
        if ($files.ContainsKey($name)) {continue}
        if ($name -notmatch $allowed) {throw 'Invalid previous file list'}
        $dst=Join-Path $mod $name.Substring(5)
        Assert-LocalPath $dst
        if (Test-Path -LiteralPath $dst) {
            if ((Get-BlobId $dst) -ne $lastFiles[$name]) {throw "Locally modified obsolete file: $name"}
            $changes.Add([pscustomobject]@{name='';target=$dst;delta=$null;bytes=0})
        }
    }
    if ($new.engine.patch -ne 'patches/DX11-AVX.delta') {throw 'Unsupported renderer'}
    Add-Change $new.engine.patch "$game\bin\AnomalyDX11AVX.exe" $new.engine "$work\slim\Anomaly\bin\AnomalyDX11AVX.exe"
    foreach ($item in $new.overrides) {
        if ($item.target -notmatch '^gamedata/(configs|scripts|shaders)/[\w./-]+$' -or $item.target.Contains('..') -or
            $item.patch -notmatch '^patches/[\w.-]+\.delta$') {throw 'Unsupported GAMMA path'}
        $dst=Join-Path $mod $item.target
        if ($item.target -eq 'gamedata/configs/axr_options.ltx') {
            $old=$mcm
            $mcm=$item.after
            if ($old -eq $mcm -and (Test-Path -LiteralPath $dst)) {continue}
            if (Test-Path -LiteralPath $dst) {
                $current=(Get-FileHash -LiteralPath $dst).Hash
                if ($current -notin $old,$mcm) {throw 'Local MCM settings differ. Keep them safe and merge the new MCM changes manually.'}
            }
        }
        $base=Join-Path "$root\MO2\mods" $item.source
        Assert-LocalPath $base
        Add-Change $item.patch $dst $item $base
    }
    $total=0
    foreach ($change in $changes) {$total+=$change.bytes}
    $result=@{revision=$Revision;tag=$ref;count=$changes.Count;bytes=$total;applied=$false
        paths=@($changes | ForEach-Object {$_.target.Substring($root.Length+1)})}
    if (!$Apply) {Write-Result $result;return}
    Test-GameClosed
    [void][IO.Directory]::CreateDirectory($stage)
    $journal=New-Object 'System.Collections.Generic.List[object]'
    $prepared=New-Object 'System.Collections.Generic.List[object]'
    foreach ($change in $changes) {
        $path="$stage\file-$($prepared.Count)"
        if ($change.name) {
            $src=Get-Payload $change.name
            if ($change.delta) {
                Assert-Digest $src $change.delta.sha256
                if (![SquadDelta]::ApplyDeltaW(0,$change.base,$src,$path)) {throw "Failed to patch $($change.name)"}
                Assert-Digest $path $change.delta.after
            } else {[IO.File]::Copy($src,$path)}
        } else {$path=''}
        $prepared.Add(@{path=$path;target=$change.target})
    }
    $stamp=@{revision=$Revision;profile=$tree['profile/modlist.txt'].sha;mcm=$mcm;files=$files}
    [IO.File]::WriteAllText("$stage\sync.json",($stamp|ConvertTo-Json))
    $prepared.Add(@{path="$stage\sync.json";target="$work\sync.json"})
    $backup="$work\backups\"+(Get-Date -Format 'yyyyMMdd-HHmmss')+'-'+[guid]::NewGuid().ToString('N').Substring(0,6)
    Test-GameClosed
    try {
        foreach ($entry in $prepared) {
            $dst=$entry.target
            Assert-LocalPath $dst
            $save=Join-Path $backup $dst.Substring($root.Length+1)
            Assert-LocalPath $save
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($dst))
            if ([IO.File]::Exists($dst)) {
                [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($save))
                if ($entry.path) {[IO.File]::Replace($entry.path,$dst,$save)}
                else {[IO.File]::Move($dst,$save)}
            } else {[IO.File]::Move($entry.path,$dst)}
            $journal.Add(@{target=$dst;backup=$save})
        }
    } catch {
        $reason=$_.Exception.Message
        for ($i=$journal.Count-1;$i -ge 0;$i--) {
            $j=$journal[$i]
            if ([IO.File]::Exists($j.target)) {[IO.File]::Move($j.target,"$stage\failed-$i")}
            if ([IO.File]::Exists($j.backup)) {[IO.File]::Move($j.backup,$j.target)}
        }
        throw "Update rolled back. $reason"
    }
    $result.applied=$true
    Write-Result $result
} finally {$guard.Dispose()}
