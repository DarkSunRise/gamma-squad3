param([switch]$Setup)
function Get-RadminClient {
    foreach ($dir in @([Environment]::GetFolderPath('ProgramFilesX86'),[Environment]::GetFolderPath('ProgramFiles'))) {
        $exe="$dir\Radmin VPN\RvRvpnGui.exe"
        if (Test-Path -LiteralPath $exe) {return $exe}
    }
}
function Get-RadminAddress {
    foreach ($card in [Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
        if ($card.OperationalStatus -ne 'Up' -or ($card.Name+' '+$card.Description) -notmatch 'Radmin VPN|Famatech Radmin') {continue}
        foreach ($ip in $card.GetIPProperties().UnicastAddresses) {
            if ($ip.Address.AddressFamily -eq 'InterNetwork' -and !$ip.Address.ToString().StartsWith('169.254.')) {
                return $ip.Address.ToString()
            }
        }
    }
}
function Confirm-RadminPublisher($File) {
    $sig=Get-AuthenticodeSignature -LiteralPath $File
    if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notmatch '(^|, )O=Famatech Corp\.(,|$)') {
        throw 'Invalid Radmin VPN signature. Check https://www.radmin-vpn.com/'
    }
}
if ($Setup) {
    $ErrorActionPreference='Stop'
    $file=Join-Path ([IO.Path]::GetTempPath()) ('RadminVPN-'+[guid]::NewGuid().ToString('N')+'.exe')
    & curl.exe -fsSL --proto '=https' --proto-redir '=https' --connect-timeout 20 --max-time 240 --retry 2 -o $file 'https://download.radmin-vpn.com/download/files/Radmin_VPN_2.1.4952.2.exe'
    if ($LASTEXITCODE) {throw 'Radmin VPN download failed. Visit https://www.radmin-vpn.com/'}
    if ((Get-FileHash -LiteralPath $file).Hash -ne '717A87141FD703BB58BB730D3282E31055BF4EA9C319177ADE9B793974A7D5A4') {
        throw 'The Radmin VPN download has changed. Check the official website.'
    }
    Confirm-RadminPublisher $file
    $result=Start-Process -FilePath $file -PassThru -Wait
    if ($result.ExitCode -notin 0,3010) {throw "Radmin VPN setup returned $($result.ExitCode)"}
}
