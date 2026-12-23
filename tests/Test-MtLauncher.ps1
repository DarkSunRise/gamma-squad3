# Windows PowerShell, offline. Load only an EXE built from a reviewed checkout.
param([Parameter(Mandatory=$true)][string]$Launcher)
$ErrorActionPreference='Stop'
$path=(Resolve-Path -LiteralPath $Launcher).Path
$asm=[Reflection.Assembly]::LoadFile($path)
$type=$asm.GetType('Backend',$true)
$flags=[Reflection.BindingFlags]'Static,NonPublic'
$select=$type.GetMethod('SelectAsset',$flags)
$verify=$type.GetMethod('Verify',$flags)
$version=$type.GetField('Version',$flags).GetValue($null)
$sha=(Get-FileHash $path).Hash.ToLowerInvariant()
$size=(Get-Item $path).Length
function New-TestRelease($v,[bool]$draft=$false) {
    @{tag_name="v$v"; draft=$draft; prerelease=($v -like '*-beta.*'); assets=@(@{
        name='Squad3.exe';state='uploaded';size=$size;digest="sha256:$sha"
        browser_download_url="https://github.com/DarkSunRise/gamma-squad3/releases/download/v$v/Squad3.exe"
    })}
}
function Find-Package($items,$current) {
    $json=ConvertTo-Json -InputObject @($items) -Depth 6 -Compress
    $select.Invoke($null,@($json.PSObject.BaseObject,$current.PSObject.BaseObject))
}
$spoof=New-TestRelease '2.0.4'
$spoof.assets[0].browser_download_url='https://example.org/Squad3.exe'
$nohash=New-TestRelease '2.0.3'
$nohash.assets[0].digest=''
$bad=@((New-TestRelease '1.9.9'),(New-TestRelease '3.0.0'),(New-TestRelease '2.0.7' $true),$spoof,$nohash)
if (Find-Package $bad '2.0.0-beta.2') {throw 'Accepted invalid release'}
$betas=$bad+@((New-TestRelease '2.0.0-beta.10'),(New-TestRelease '2.0.0-beta.2'))
if ((Find-Package $betas '2.0.0-beta.1').browser_download_url -notmatch 'beta\.10/') {throw 'Bad numeric sort'}
if (Find-Package $betas '2.0.0') {throw 'Downgrade'}
if (Find-Package @((New-TestRelease $version)) $version) {throw 'Same release'}
$next=Find-Package ($betas+@((New-TestRelease '2.0.0'))) '2.0.0-beta.2'
if (!$next.browser_download_url.EndsWith('/v2.0.0/Squad3.exe')) {throw 'Prefer final over beta'}
$verify.Invoke($null,@($path.PSObject.BaseObject,$next.PSObject.BaseObject))
$next.digest='sha256:'+('0'*64)
$rejected=$false
try { $verify.Invoke($null,@($path.PSObject.BaseObject,$next.PSObject.BaseObject)) } catch { $rejected=$_.Exception.ToString().Contains('SHA-256') }
if (!$rejected) {throw 'Accepted mismatched hash'}
Add-Type -AssemblyName System.IO.Compression
$stream=$asm.GetManifestResourceStream('player.zip')
$zip=[IO.Compression.ZipArchive]::new($stream,[IO.Compression.ZipArchiveMode]::Read)
try {
    foreach ($required in 'mt/Install-MT.ps1','mt/Dependencies.ps1','mt/Base.ps1','mt/runtime.json','mt/engine-0.delta','mt/engine-1.delta','mt/update.py','mt/coop/gamedata/scripts/zcc_casual_coop.script') {
        if (!$zip.GetEntry($required)) {throw "Missing $required"}
    }
    foreach ($item in $zip.Entries) {
        if ($item.FullName -match '\.\.|:|^/|\\|\.(pdb|exe|dll|scop|xrr_peers|zip|log)$') {throw $item.FullName}
    }
} finally {$zip.Dispose(); $stream.Dispose()}
$stream=$asm.GetManifestResourceStream('online.zip')
$zip=[IO.Compression.ZipArchive]::new($stream,[IO.Compression.ZipArchiveMode]::Read)
try {
    foreach ($required in 'Install.ps1','files/Play.ps1','files/bin/AnomalyDX11AVX.exe','files/gamedata/scripts/modxml_s3_online.script') {
        if (!$zip.GetEntry("Squad3-Online/$required")) {throw "Missing $required"}
    }
    # The address of a server is sent to its players, never published.
    if ($zip.GetEntry('Squad3-Online/server.txt')) {throw 'The package names a server'}
    foreach ($item in $zip.Entries) {
        if ($item.FullName -match '\.\.|:|^/|\\|\.(pdb|dll|scop|xrr_peers|zip|log|key|bin)$') {throw $item.FullName}
    }
} finally {$zip.Dispose(); $stream.Dispose()}
$address=$type.GetMethod('Address',$flags)
$name=$type.GetMethod('ValidName',$flags)
foreach ($case in @('1.2.3.4','1.2.3.4'),@(' zone.example.org:28780 ','zone.example.org:28780'),@('squad3:1.2.3.4','1.2.3.4'),
                   @('https://example.github.io/page/#zone.example.org','zone.example.org'),@('1.2.3.4 -s3','') ,@("a';b",''),@('','')) {
    if ($address.Invoke($null,@($case[0].PSObject.BaseObject)) -cne $case[1]) {throw "Address $($case[0])"}
}
foreach ($good in 'Sidor','a_1') {if (!$name.Invoke($null,@($good.PSObject.BaseObject))) {throw "Refused $good"}}
foreach ($bad in 'Player','two words',"a'b",'','abcdefghijklmnopqrstu') {if ($name.Invoke($null,@($bad.PSObject.BaseObject))) {throw "Accepted $bad"}}
"PASS $version release channel, ordering, hash rejection, embedded files, online address and name"
