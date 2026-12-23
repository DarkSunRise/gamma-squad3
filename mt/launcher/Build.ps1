param([Parameter(Mandatory=$true)][string]$Payload,[Parameter(Mandatory=$true)][string]$Online,[Parameter(Mandatory=$true)][string]$Output)
$ErrorActionPreference='Stop'
$payloadPath=(Resolve-Path -LiteralPath $Payload).Path
$onlinePath=(Resolve-Path -LiteralPath $Online).Path
$out=[IO.Path]::GetFullPath($Output)
if (Test-Path -LiteralPath $out) {throw "Use a fresh build directory: $out"}
[void][IO.Directory]::CreateDirectory((Split-Path $out))
$csc="$env:SystemRoot\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
. "$PSScriptRoot\Icon.ps1"
New-SquadIcon "$out.ico"
& $csc /nologo /target:winexe /platform:x64 /optimize+ /codepage:65001 "/out:$out" "/win32icon:$out.ico" "/resource:$payloadPath,player.zip" "/resource:$onlinePath,online.zip" /r:System.Windows.Forms.dll /r:System.Drawing.dll /r:System.IO.Compression.dll /r:System.IO.Compression.FileSystem.dll /r:System.Web.Extensions.dll "$PSScriptRoot\Program.cs" "$PSScriptRoot\Backend.cs" "$PSScriptRoot\MainForm.cs"
if ($LASTEXITCODE) {throw 'Failed to build Squad3.exe'}
Get-FileHash -LiteralPath $out -Algorithm SHA256
