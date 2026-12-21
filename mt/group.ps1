# First run python -B mt/group.py once. Use only its disposable Group0..4.
param([string]$BuildRoot,[switch]$CheckOnly)
$ErrorActionPreference='Stop'
if (!$BuildRoot) { $BuildRoot=(Join-Path (Split-Path $PSScriptRoot) 'build\mt') }
$root=(Resolve-Path -LiteralPath $BuildRoot).Path
$spec="$PSScriptRoot\gamma-smoke.lua"
if (($root+$spec) -match '\s' -or !(Test-Path -LiteralPath $spec)) {throw 'Use short paths without spaces'}
$players=foreach ($i in 0..4) {
    $game="$root\Group$i"
    $profile=if ($i) {'peer'} else {'host'}
    $role=if ($i) {"peer$i"} else {'host'}
    $bin="$game\bin"
    $qa="$game\qa-$profile"
    $exe="$bin\AnomalyDX11AVX.exe"
    $config=Get-Content -LiteralPath "$qa\qa.ltx"
    $fs=Get-Content -LiteralPath "$game\qa-$profile.ltx" -Raw
    $hosting=if ($i) {'off'} else {'on'}
    foreach ($line in "xrr_player_name SquadQA$i","xrr_host_session $hosting",'xrr_host_steam off',
                     'xrr_host_lan_port 28747','xrr_max_players 4') {
        if ($config -notcontains $line) {throw "Wrong $role profile. Expected $line"}
    }
    if (!$fs.Contains("qa-$profile\") -or !(Test-Path -LiteralPath $exe) -or
        !(Test-Path -LiteralPath "$game\gamedata\scripts\modxml_xrr_test.script")) {
        throw "Incomplete QA instance $game"
    }
    $cli="-fsltx qa-$profile.ltx -ltx qa.ltx -nointro -no_focus -silent_error_mode -xrr_role $role -xrr_peers 4 -xrr_connect 127.0.0.1:28747 -xrr_test $spec -zcc_bags"
    [pscustomobject]@{Role=$role;Bin=$bin;Exe=$exe;Qa=$qa;Cli=$cli;Process=$null;Start=$null}
}
if ($CheckOnly) { $players | Select-Object Role,Exe,Cli; return }
if (Get-Process -Name AnomalyDX11AVX -ErrorAction SilentlyContinue) {throw 'Run the five-player check on its own.'}
$started=Get-Date
foreach ($player in $players) {
    if ($player.Role -ne 'host') {
        Start-Sleep -Seconds 20
        foreach ($other in $players) {
            if ($other.Process -and $other.Process.HasExited) {throw "Early exit: $($other.Role)"}
        }
    }
    $os=Get-CimInstance Win32_OperatingSystem
    $ram=[math]::Round($os.FreePhysicalMemory/1MB,1)
    $commit=[math]::Round($os.FreeVirtualMemory/1MB,1)
    if ($ram -lt 7 -or $commit -lt 9) {throw "Low memory, remaining RAM $ram GiB, commit $commit GiB. See running QA PIDs above."}
    $player.Start=Get-Date
    $player.Process=Start-Process -FilePath $player.Exe -WorkingDirectory $player.Bin -WindowStyle Hidden -ArgumentList $player.Cli -PassThru
    Write-Output "QA $($player.Role) PID $($player.Process.Id), free RAM $ram GiB, commit $commit GiB"
}
$ids=@{}
$failed=@()
foreach ($player in $players) {
    $p=$player.Process
    $role=$player.Role
    $remaining=[int][Math]::Max(1,($started.AddMinutes(14)-(Get-Date)).TotalMilliseconds)
    if (!$p.WaitForExit($remaining)) {throw "Timeout $role PID $($p.Id)"}
    $log=Get-ChildItem "$($player.Qa)\logs\xray*.log" | Where-Object LastWriteTime -ge $player.Start |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if (!$log) {throw "No new log from $role"}
    Copy-Item -LiteralPath $log.FullName -Destination "$root\logs\group-$role-$($p.Id).log"
    $lines=Select-String -Path $log.FullName -Pattern '\[xrr_test\]|FATAL ERROR|UnhandledFilter|LUA error:' | ForEach-Object {$_.Line}
    $passes=@($lines -match ' PASS ').Count
    Write-Output "$role checks passed: $passes"
    $lines -match 'FAIL |ERROR |DONE |confirmed item=|host verified |connected peers:'
    if ($p.ExitCode -ne 0 -or !($lines -match "\[xrr_test\]\[$role\] DONE ok failures=0") -or
        ($lines -match 'FATAL ERROR|UnhandledFilter|LUA error:') -or
        ($role -eq 'host' -and @($lines -match 'PASS unique bag for SquadQA[1-4]$').Count -ne 4)) {
        $failed+=$role
    }
    $identity=Get-FileHash -LiteralPath "$($player.Qa)\xrrazom_lan_id.bin"
    $ids[$identity.Hash]=$true
}
if ($failed.Count -or $ids.Count -ne 5) {throw "Failed: $failed, distinct identities: $($ids.Count)"}
Write-Output 'PASS group: 5 LAN identities, 4 joined guests and distinct backpacks'
