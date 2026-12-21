# No GitHub, account, installed game or PowerShell modules needed.
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$tokens=$null
$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile(
    (Resolve-Path "$PSScriptRoot\..\Sync.ps1").Path,[ref]$tokens,[ref]$errors)
if ($errors.Count) {throw $errors[0]}
$selector=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Get-PlayerTag'},$true)
$select=$selector.Body.GetScriptBlock()
$work=Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($work)
function Assert-LocalPath($Path) {if ($Path -ne "$work\releases.json") {throw 'Unexpected request'}}
function Get-RemoteFile($Url,$File) {
    if ($Url -notmatch '/releases\?per_page=100&page=(\d+)$') {throw 'Wrong feed'}
    $index=[int]$Matches[1]-1
    Assert-LocalPath $File
    [IO.File]::WriteAllText($File,$pages[$index])
}
function Assert-Choice([string]$Expected,[string[]]$pages) {
    $actual=& $select
    if ($actual -ne $Expected) {throw "Expected $Expected, got $actual"}
}
try {
    Assert-Choice 'launcher-153-bootstrap' @('[]')
    $skip='{"tag_name":"v2.0.0","draft":false,"prerelease":false}'
    Assert-Choice 'launcher-153-bootstrap' @("[$skip]")
    Assert-Choice 'v1.10.0' @('[
        {"tag_name":"v1.9.9","draft":false,"prerelease":false},
        {"tag_name":"v1.10.0","draft":false,"prerelease":false},
        {"tag_name":"v1.11.0","draft":false,"prerelease":true},
        {"tag_name":"v1.12.0","draft":true,"prerelease":false},
        {"tag_name":"v1.13.0-rc.1","draft":false,"prerelease":false},
        {"tag_name":"main","draft":false,"prerelease":false}
    ]')
    $full='['+((@($skip)*100) -join ',')+']'
    Assert-Choice 'v1.0.1' @($full,'[{"tag_name":"v1.0.1","draft":false,"prerelease":false}]')
    Write-Output 'PASS player channel'
} finally {
    [IO.File]::Delete("$work\releases.json")
    [IO.Directory]::Delete($work)
}
