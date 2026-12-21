param([ValidateSet('render','host','peer','solo','field','combat-host','combat-peer')][string]$Role='render',
      [string]$BuildRoot,[switch]$Passive,
      [ValidateSet('save','resume','travel','quest','trade','rescue')][string]$Scenario)
$ErrorActionPreference='Stop'
if ($Passive -and $Role -notlike 'combat-*') {throw 'Use -Passive with combat-host and combat-peer.'}
if ($Scenario -and $Role -notin 'host','peer') {throw 'Select host or peer for a paired scenario.'}
$repo=Split-Path $PSScriptRoot
$root="$repo\build\mt"
if ($BuildRoot) { $root=(Resolve-Path -LiteralPath $BuildRoot).Path }
$instance="$root\Game"
$roleName='host'
$profile='host'
$peers=1
$spec="$root\logs\network-$Role.lua"
$extra='-zcc_bags'
if ($Role -in 'peer','combat-peer') { $instance="$root\Peer"; $roleName='peer'; $profile='peer' }
if ($Role -eq 'solo') { $peers=0 }
if ($Scenario) {
    $scriptName=if ($Scenario -in 'save','resume') {'persistence'} else {$Scenario}
    $spec="$PSScriptRoot\$scriptName.lua"
    if (!(Test-Path -LiteralPath $spec)) {throw "Missing scenario $spec"}
    $extra="-xrr_run $Scenario"
    if ($Scenario -eq 'resume') { $extra+=' -xrr_save s3_cold' }
} elseif ($Role -eq 'render') {
    $profile='menu'
    $peers=0
    $spec="$repo\tests\render.lua"
    $extra=''
} elseif ($Role -like 'combat-*') {
    $spec="$PSScriptRoot\combat.lua"
    $extra=if ($Passive) {'-s3_passive'} else {''}
} elseif ($Role -eq 'field') {
    $peers=0
    $spec="$PSScriptRoot\field.lua"
    $extra=''
} else {
    $smoke=[IO.File]::ReadAllText("$PSScriptRoot\gamma-smoke.lua")
    $mark='    check_tech(t)'
    if (!$smoke.Contains($mark)) { throw 'Review GAMMA smoke test.' }
    $capture='    t.main(function() exec_console_cmd("screenshot network") end)'
    [IO.File]::WriteAllText($spec,$smoke.Replace($mark,$capture+"`n"+$mark))
}
$bin="$instance\bin"
$exe="$bin\AnomalyDX11AVX.exe"
if (!(Test-Path "$instance\gamedata\scripts\modxml_xrr_test.script")) { throw 'Run prepare.py qa first.' }
if ($Scenario -eq 'resume') {
    if (!(Select-String -Quiet -SimpleMatch -Path "$instance\gamedata\scripts\modxml_xrr_test.script" -Pattern 'Loading QA save')) { throw 'Refresh the QA runner with clean-qa and qa first.' }
    if (!(Test-Path "$instance\qa-$profile\logs\s3_cold.txt")) { throw 'Run the save pair first.' }
    if ($Role -eq 'host' -and !(Test-Path "$instance\qa-$profile\savedgames\s3_cold.scop")) { throw 'No saved QA world.' }
}
if (Get-Process AnomalyDX11AVX -ErrorAction SilentlyContinue | Where-Object Path -eq $exe) { throw "Busy: $exe" }
$qa="$instance\qa-$profile"
$argsGame="-fsltx qa-$profile.ltx -ltx qa.ltx -nointro -no_focus -silent_error_mode -xrr_role $roleName -xrr_peers $peers -xrr_connect 127.0.0.1:28746 -xrr_test $spec $extra"
$start=Get-Date
$p=Start-Process -FilePath $exe -WorkingDirectory $bin -WindowStyle Hidden -ArgumentList $argsGame -PassThru
Write-Output "QA $Role PID $($p.Id)"
if (!$p.WaitForExit(720000)) { throw "Timeout: $Role PID $($p.Id)" }
$log=Get-ChildItem "$qa\logs\xray*.log" | Where-Object LastWriteTime -ge $start | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if (!$log) { throw "No log, exit $($p.ExitCode)" }
$prefix=if ($Scenario) {"$Scenario-"} else {''}
Copy-Item -LiteralPath $log.FullName -Destination "$root\logs\$prefix$Role-$($p.Id).log"
$lines=Select-String -Path $log.FullName -Pattern '\[xrr_test\]|\[render-test\]|FATAL ERROR|UnhandledFilter|LUA error:|\[error\]Arguments' | ForEach-Object {$_.Line}
$lines | Select-Object -Last 23
if ($p.ExitCode -ne 0 -or !($lines -match 'DONE ok failures=0') -or ($lines -match 'FATAL ERROR|UnhandledFilter|LUA error:')) {throw "QA $Role failed, exit $($p.ExitCode)"}
if ($Scenario -and ($lines -match '\[xrr_test\].*\b(FAIL|ERROR)\b')) {throw "QA $Scenario $Role reported an earlier failure"}
if ($Scenario -eq 'travel' -and !($lines -match 'ROUNDTRIP OK')) {throw 'Trip incomplete'}
if ($Scenario -eq 'resume' -and @($lines -match ' PASS restored ').Count -ne 8) {throw 'Incomplete restore comparison'}
if ($Scenario -eq 'save' -and $Role -eq 'host') {
    foreach ($ext in 'scop','scoc','xrr_peers') {
        $file=Get-Item -LiteralPath "$qa\savedgames\s3_cold.$ext"
        if ($file.Length -eq 0 -or $file.LastWriteTime -lt $start) {throw "Missing fresh $ext"}
    }
}
if ($Role -eq 'render') {
    $frames=@(Get-ChildItem "$qa\screenshots\*.png" | Where-Object LastWriteTime -ge $start | Sort-Object LastWriteTime)
    if (!($lines -match 'applied MCM') -or $frames.Count -ne 3 -or $frames[0].Name -notmatch '\(mainmenu\)' -or $frames[1].Name -match '\(mainmenu\)' -or $frames[2].Name -match '\(mainmenu\)') {throw 'Expected menu after Apply and two world frames'}
    & "$repo\tests\Test-Render.ps1" -Frame $frames.FullName
}
Write-Output "PASS $Role"
