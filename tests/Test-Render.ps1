# Windows PowerShell 5.1. Use -Frame for an offline check of an engine PNG.
[CmdletBinding(DefaultParameterSetName='Run')]
param(
    [Parameter(ParameterSetName='Frame', Mandatory=$true)]
    [string[]]$Frame,
    [Parameter(ParameterSetName='Run')]
    [string]$GammaRoot = "$PSScriptRoot\..\..\GAMMA"
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

function Assert-RenderedFrame([string]$Path) {
    $image = [Drawing.Bitmap]::new((Resolve-Path -LiteralPath $Path).Path)
    try {
        # Ignore HUD at the edges. A cursor, reticle or prompt in one area
        # should not hide a missing scene. Sample 8x8 points per tile.
        $visible = 0
        for ($row = 0; $row -lt 6; $row++) {
            for ($col = 0; $col -lt 8; $col++) {
                $low = 255
                $high = 0
                $lit = 0
                for ($i = 0; $i -lt 64; $i++) {
                    $x = [int]($image.Width * (0.2 + 0.6 * (8*$col + ($i % 8) + 0.5) / 64))
                    $y = [int]($image.Height * (0.2 + 0.6 * (8*$row + [math]::Floor($i / 8) + 0.5) / 48))
                    $pixel = $image.GetPixel($x, $y)
                    $value = ([int]$pixel.R + 2*$pixel.G + $pixel.B) / 4
                    # The dawn spawn can be nearly black indoors even with
                    # correct lighting. Keep low-contrast textures in shadow.
                    if ($value -gt 1) { $lit++ }
                    if ($value -gt $high) { $high = $value }
                    if ($value -lt $low) { $low = $value }
                }
                if ($lit -ge 16 -and $high - $low -ge 2) { $visible++ }
            }
        }
        Write-Output "$visible/48 detailed tiles in $Path"
        if ($visible -lt 16) { throw "Black or uniform scene in $Path" }
    } finally { $image.Dispose() }
}

if ($PSCmdlet.ParameterSetName -eq 'Frame') {
    foreach ($path in $Frame) { Assert-RenderedFrame $path }
    return
}

# The dev profile uses the xrRazom test runner and an isolated app_data_root.
$root = (Resolve-Path -LiteralPath $GammaRoot).Path
$mo = "$root\MO2"
$ini = "$mo\ModOrganizer.ini"
$spec = "$PSScriptRoot\render.lua"
if (Get-Process ModOrganizer,AnomalyDX11AVX -ErrorAction SilentlyContinue) {
    throw 'Close Mod Organizer and Anomaly before running this test.'
}
if ($spec -match '\s') { throw 'The xrRazom test runner needs a path without spaces.' }
if (!(Test-Path -LiteralPath $spec) -or
    !(Select-String -Quiet -LiteralPath "$mo\profiles\Squad3QA\modlist.txt" -Pattern '^\+Squad3Test$') -or
    !(Select-String -Quiet -LiteralPath "$root\Anomaly\qa-menu.ltx" -Pattern '^\$app_data_root\$\s*=.*\|\s*qa-menu\\\s*$')) {
    throw 'Missing isolated Squad3QA setup. Run GAMMA/tools/prepare-test.py in the dev workspace.'
}
$encoding = [Text.Encoding]::GetEncoding(28591)
$original = [regex]::Match([IO.File]::ReadAllText($ini,$encoding), '(?m)^selected_profile=[^\r\n]+').Value
if (!$original) { throw 'Missing MO2 profile selection.' }
$argsGame = "-fsltx qa-menu.ltx -ltx qa.ltx -nointro -no_focus -silent_error_mode -xrr_role host -xrr_peers 0 -xrr_test $spec"
$start = Get-Date
$process = Start-Process -FilePath "$mo\ModOrganizer.exe" -WorkingDirectory $mo -WindowStyle Hidden -PassThru `
    -ArgumentList ('-p Squad3QA run -e -a "' + $argsGame + '" "Anomaly (DX11-AVX)"')
if (!$process.WaitForExit(300000)) { throw 'QA timeout. Close the test instance before restoring the MO2 profile.' }
$current = [IO.File]::ReadAllText($ini,$encoding)
$restored = $current.Replace('selected_profile=@ByteArray(Squad3QA)', $original)
if ($restored -cne $current) { [IO.File]::WriteAllText($ini,$restored,$encoding) }
if ($process.ExitCode -ne 0) { throw "MO2 exited with $($process.ExitCode)" }

$roots = "$mo\overwrite\qa-menu", "$root\Anomaly\qa-menu"
$logs = @(foreach ($dir in $roots) {
    Get-ChildItem "$dir\logs\xray*.log" -File -ErrorAction SilentlyContinue | Where-Object LastWriteTime -ge $start
})
if ($logs.Count -ne 1) { throw 'Expected one new QA log.' }
$log = Get-Content -LiteralPath $logs[0].FullName -Raw
if ($log -notmatch '\[render-test\] applied MCM' -or $log -notmatch '\[xrr_test\].*DONE ok failures=0' -or
    $log -match 'FATAL ERROR|UnhandledFilter|LUA error:') { throw "Check $($logs[0].FullName)" }
$frames = @(foreach ($dir in $roots) {
    Get-ChildItem "$dir\screenshots\*.png" -File -ErrorAction SilentlyContinue | Where-Object LastWriteTime -ge $start
})
$frames = @($frames | Sort-Object LastWriteTime)
if ($frames.Count -ne 3 -or $frames[0].Name -notmatch '\(mainmenu\)' -or
    $frames[1].Name -match '\(mainmenu\)' -or $frames[2].Name -match '\(mainmenu\)') {
    throw 'Expected a fresh menu PNG followed by two in-game PNGs.'
}
foreach ($frameFile in $frames) { Assert-RenderedFrame $frameFile.FullName }
Write-Output 'PASS: menu after Apply and two in-game frames.'
