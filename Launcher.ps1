param([string]$Destination,[string]$Preview)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()
. "$PSScriptRoot\VPN.ps1"
$installedUI=(Split-Path $PSScriptRoot -Leaf) -eq 'ui'
if (!$Destination) {
    if ($installedUI) {$Destination=Split-Path (Split-Path $PSScriptRoot)}
    elseif (Test-Path 'D:\') {$Destination='D:\Squad3'}
    else {$Destination='C:\Squad3'}
}
$bg='#121919'
$card='#202A2A'
$white='#F1F4ED'
$muted='#B0BFB9'
$mint='#B3E388'
$orange='#FFC177'
function Color($value) {[Drawing.ColorTranslator]::FromHtml($value)}
function New-UiItem($kind,$parent,$x,$y,$w,$h,$text,$size,$fg,$fill,$bold=$false) {
    $item=New-Object ("Windows.Forms."+$kind)
    $item.SetBounds($x,$y,$w,$h)
    $item.Text=$text
    $item.ForeColor=Color $fg
    $item.BackColor=Color $fill
    $style=if ($bold) {[Drawing.FontStyle]::Bold} else {[Drawing.FontStyle]::Regular}
    $item.Font=[Drawing.Font]::new('Segoe UI',[single]$size,$style,[Drawing.GraphicsUnit]::Pixel)
    if ($kind -eq 'Button') {
        $item.FlatStyle='Flat'
        $item.FlatAppearance.BorderSize=0
        $item.Cursor='Hand'
        $item.UseVisualStyleBackColor=$false
    }
    if ($kind -eq 'Label') {$item.TextAlign='MiddleLeft'}
    $parent.Controls.Add($item)
    return $item
}
$form=New-Object Windows.Forms.Form
$form.Text='Squad3  /  GAMMA Co-op'
$form.BackColor=Color $bg
$form.ClientSize=[Drawing.Size]::new(740,550)
$form.StartPosition='CenterScreen'
$form.FormBorderStyle='FixedSingle'
$form.MaximizeBox=$false
$form.AutoScaleMode='None'
$null=New-UiItem Label $form 28 16 195 52 'SQUAD 3' 35 $mint $bg $true
$null=New-UiItem Label $form 212 24 318 39 'GAMMA   /   КООПЕРАТИВ' 15 $muted $bg $true
$help=New-UiItem Button $form 545 25 167 36 'Как подключиться' 14 $white '#2E3D3C'
$top=New-UiItem Panel $form 28 84 684 186 '' 14 $white $card
$null=New-UiItem Label $top 18 11 240 30 'ПАПКА ИГРЫ' 13 $muted $card $true
$disk=New-UiItem Label $top 275 11 390 30 '' 13 $muted $card
$disk.TextAlign='MiddleRight'
$path=New-UiItem TextBox $top 20 47 528 30 $Destination 17 $white $bg
$path.BorderStyle='FixedSingle'
$browse=New-UiItem Button $top 560 43 104 35 'Выбрать' 14 $white '#374746'
$state=New-UiItem Label $top 18 81 650 34 '' 14 $white $card
$primary=New-UiItem Button $top 20 123 310 44 'Установить' 16 $bg $mint $true
$update=New-UiItem Button $top 342 123 322 44 'Проверить обновления' 15 $white '#38514B' $true
$panel=New-UiItem Panel $form 28 284 684 108 '' 14 $white $card
$null=New-UiItem Label $panel 18 12 300 30 'Radmin VPN' 18 $white $card $true
$network=New-UiItem Label $panel 18 46 318 47 '' 14 $muted $card
$vpn=New-UiItem Button $panel 348 33 155 42 'Установить VPN' 14 $white '#374746'
$copy=New-UiItem Button $panel 513 33 151 42 'Скопировать IP' 14 $white '#374746'
$status=New-UiItem Label $form 28 406 684 50 '' 14 $white $bg
$bar=New-UiItem ProgressBar $form 28 464 684 6 '' 12 $white $bg
$bar.Style='Continuous'
$version=New-UiItem Label $form 28 493 478 30 'GAMMA 0.9.5.1    /    xrRazom 1.5    /    DX11 AVX' 13 $muted $bg
$logs=New-UiItem Button $form 546 489 166 36 'Журнал' 13 $white '#374746'
$logs.Visible=$false
$script:worker=$null
$script:busy=$false
$script:launch=''
function Show-Note($text,$warning=$false) {
    $status.Text=$text
    $status.ForeColor=Color $(if ($warning) {$orange} else {$white})
}
function Show-Network {
    $script:ip=Get-RadminAddress
    $script:client=Get-RadminClient
    $vpn.Text=if ($script:client) {'Открыть VPN'} else {'Установить VPN'}
    $copy.Text=if ($script:ip) {'Скопировать IP'} else {'Справка VPN'}
    $port=27015
    if ($script:ip -and $script:launch) {
        $cfg=if ($script:launch -eq 'Play-Coop.cmd') {'appdata\user.ltx'} else {'Anomaly\appdata\user.ltx'}
        if (Test-Path -LiteralPath "$($path.Text)\$cfg") {
            $line=Select-String -LiteralPath "$($path.Text)\$cfg" -Pattern '^xrr_host_lan_port (\d+)' | Select-Object -Last 1
            if ($line) {$port=$line.Matches[0].Groups[1].Value}
        }
    }
    $script:address=[string]$script:ip+':'+$port
    $network.Text=if ($script:ip) {"Мой адрес   $script:address"} elseif ($script:client) {'Откройте VPN и войдите в сеть хоста.'} else {'Дополнительно для игры через интернет без Steam.'}
}
function Show-Installation {
    $dir=$path.Text.Trim().TrimEnd('\')
    $script:launch=''
    $disk.Text=''
    if ($dir -notmatch '^[A-Za-z]:\\[^":*?<>|]+$' -or $dir.Contains('..')) {
        $state.Text='Выберите локальную папку, например D:\Squad3'
        $primary.Enabled=$false
        $update.Enabled=$false
        return
    }
    try {
        $drive=[IO.DriveInfo]::new($dir.Substring(0,3))
        $disk.Text="Свободно   $([math]::Floor($drive.AvailableFreeSpace/1GB)) ГиБ"
    } catch {}
    if ((Test-Path -LiteralPath "$dir\Play-GAMMA-Coop.cmd") -and (Test-Path -LiteralPath "$dir\MO2\profiles\Squad3\modlist.txt")) {
        $script:launch='Play-GAMMA-Coop.cmd'
    } elseif ((Test-Path -LiteralPath "$dir\Play-Coop.cmd") -and (Test-Path -LiteralPath "$dir\Squad3-default.ltx")) {
        $script:launch='Play-Coop.cmd'
    }
    $update.Enabled=[bool]$script:launch
    if ($script:launch) {
        $primary.Enabled=$true
        $primary.Text='Играть'
        $edition=if ($script:launch -eq 'Play-Coop.cmd') {'Portable'} else {'Mod Organizer 2'}
        $state.Text="Игра установлена    /    $edition"
        if (Test-Path -LiteralPath "$dir\.squad3\sync.json") {
            try {
                $id=(Get-Content -Raw -LiteralPath "$dir\.squad3\sync.json"|ConvertFrom-Json).revision
                $state.Text+='    /    '+$id.Substring(0,7)
            } catch {}
        }
    } else {
        $primary.Enabled=!$installedUI
        $primary.Text=if (Test-Path -LiteralPath "$dir\.squad3\install-v1") {'Продолжить установку'} else {'Установить'}
        $state.Text=if ($installedUI) {'Выберите существующую игру. Для новой установки нужен ZIP.'} else {'Для установки нужно 105 ГиБ и пустая папка без пробелов и кириллицы.'}
    }
}
function Set-Busy($value) {
    $script:busy=$value
    foreach ($c in $path,$browse,$primary,$update,$vpn) {$c.Enabled=!$value}
    if ($value) {$bar.Style='Marquee';$bar.MarqueeAnimationSpeed=24}
    else {$bar.Style='Continuous';$bar.Value=0;Show-Installation;Show-Network}
}
function Start-Task($action,$file,$parameters,$message) {
    try {
        Set-Busy $true
        Show-Note $message
        $script:action=$action
        $script:sessionFolder=Join-Path ([IO.Path]::GetTempPath()) ('Squad3-'+[guid]::NewGuid().ToString('N'))
        [void][IO.Directory]::CreateDirectory($script:sessionFolder)
        $logs.Visible=$true
        $script:report="$script:sessionFolder\result.json"
        if ($file -eq 'Sync.ps1') {$parameters+=' -Report "'+$script:report+'"'}
        $argsText='-NoProfile -ExecutionPolicy Bypass -File "'+$PSScriptRoot+'\'+$file+'" '+$parameters
        $script:worker=Start-Process -FilePath "$PSHOME\powershell.exe" -ArgumentList $argsText -WindowStyle Hidden -PassThru -RedirectStandardOutput "$script:sessionFolder\output.log" -RedirectStandardError "$script:sessionFolder\error.log"
        # Windows PowerShell 5.1 needs the process handle before exit to retain ExitCode.
        $null=$script:worker.Handle
    } catch {Set-Busy $false;Show-Note $_.Exception.Message $true}
}
function Get-DestinationArg {return '-Destination "'+$path.Text.Trim().TrimEnd('\')+'"'}
$primary.Add_Click({
    if ($script:launch) {
        try {
            $dir=$path.Text.Trim().TrimEnd('\')
            Start-Process -FilePath "$dir\$script:launch" -WorkingDirectory $dir -WindowStyle Hidden
            Show-Note 'Игра запускается. Первая компиляция шейдеров может занять несколько минут.'
        } catch {Show-Note $_.Exception.Message $true}
    } else {
        Start-Task install 'Install.ps1' (Get-DestinationArg) 'Проверяем библиотеки и устанавливаем GAMMA…'
    }
})
$browse.Add_Click({
    $dialog=New-Object Windows.Forms.FolderBrowserDialog
    $dialog.Description='Выберите новую пустую папку или папку, в которой уже установлена Squad3'
    if ($dialog.ShowDialog($form) -eq 'OK') {$path.Text=$dialog.SelectedPath}
    $dialog.Dispose()
})
$path.Add_TextChanged({Show-Installation})
$update.Add_Click({Start-Task check 'Sync.ps1' (Get-DestinationArg) 'Сравниваем файлы сборки с GitHub…'})
$logs.Add_Click({if ($script:sessionFolder) {Start-Process explorer.exe -ArgumentList ('"'+$script:sessionFolder+'"')}})
$vpn.Add_Click({
    try {
        if ($script:client) {
            Confirm-RadminPublisher $script:client
            Start-Process -FilePath $script:client
        } else {
            $ask="Скачать и открыть официальный установщик Radmin VPN от Famatech? Программа добавляет сетевой адаптер. Скачивая программу, вы принимаете условия на www.radmin-vpn.com/ru/."
            if ([Windows.Forms.MessageBox]::Show($form,$ask,'Radmin VPN','YesNo','Question') -eq 'Yes') {
                Start-Task vpn 'VPN.ps1' '-Setup' 'Скачиваем и проверяем Radmin VPN. Завершите установку в окне Famatech.'
            }
        }
    } catch {Show-Note $_.Exception.Message $true}
})
$copy.Add_Click({
    if ($script:ip) {[Windows.Forms.Clipboard]::SetText($script:address);Show-Note 'Адрес скопирован. Если вы хост, отправьте его друзьям в личном сообщении.'}
    else {Start-Process 'https://www.radmin-vpn.com/ru/help/'}
})
$help.Add_Click({
    $guide=@'
1. Для игры через Radmin VPN все выходят из Steam. Хост создаёт сеть в Radmin и сообщает друзьям имя сети и пароль лично. Остальные выбирают «Присоединиться к сети».

2. Хост включает хостинг при старте игры в настройках xrRazom. Хостинг через Steam ID выключен. Хост загружает мир и копирует свой адрес здесь.

3. Друзья нажимают «Подключиться к сессии» в главном меню и вводят адрес хоста с портом. Сохраняйте свои ники между сессиями.

Для Steam или Tailscale см. PLAY-RU.txt в папке игры.
'@
    [void][Windows.Forms.MessageBox]::Show($form,$guide,'Совместная игра','OK','Information')
})
$timer=New-Object Windows.Forms.Timer
$timer.Interval=1200
$timer.Add_Tick({
    if (!$script:worker) {if (!$script:busy) {Show-Network};return}
    if (!$script:worker.HasExited) {
        if ($script:action -eq 'install') {
            $latest=Get-Content -LiteralPath "$script:sessionFolder\output.log" -Tail 1 -ErrorAction SilentlyContinue
            if ($latest) {Show-Note ($latest -replace '\x1b\[[0-9;]*m','')}
        }
        return
    }
    $script:worker.WaitForExit()
    $exitCode=$script:worker.ExitCode
    $script:worker.Dispose()
    $script:worker=$null
    try {
        if ($exitCode -ne 0) {
            $reason=Get-Content "$script:sessionFolder\error.log" -First 1
            if (!$reason) {$reason="Код ошибки $exitCode"}
            throw "$reason  •  См. журнал."
        }
        if ($script:action -eq 'install') {Show-Note 'Установка завершена. В следующий раз запустите Squad3.cmd из папки игры.'}
        elseif ($script:action -eq 'vpn') {Show-Note 'Откройте Radmin VPN и создайте сеть или присоединитесь к друзьям.'}
        else {
            $data=Get-Content -Raw -LiteralPath $script:report -Encoding UTF8|ConvertFrom-Json
            $short=$data.revision.Substring(0,7)
            if ($data.applied) {Show-Note "Обновлено до $short. Для обновления самого окна откройте Squad3.cmd заново."}
            elseif (!$data.count) {Show-Note "Установлена последняя версия   /   $short"}
            else {
                $kb=[math]::Ceiling($data.bytes/1024)
                $gap=[Environment]::NewLine+[Environment]::NewLine
                $ask="Версия $short. Изменено файлов — $($data.count). Докачать — $kb КБ.$gap"
                $ask+=($data.paths|Select-Object -First 8) -join [Environment]::NewLine
                $ask+=$gap+"Закройте игру и MO2. Сохранить резервную копию и применить изменения?"
                if ([Windows.Forms.MessageBox]::Show($form,$ask,'Обновление Squad3','YesNo','Question') -eq 'Yes') {
                    Start-Task apply 'Sync.ps1' ((Get-DestinationArg)+' -Revision '+$data.revision+' -Apply') 'Проверяем загрузки и сохраняем резервные копии…'
                    return
                }
                Show-Note 'Обновление отложено. Игровые файлы не изменены.'
            }
        }
    } catch {Show-Note $_.Exception.Message $true}
    Set-Busy $false
})
$form.Add_FormClosing({param($sender,$eventArgs)
    if ($script:busy) {$eventArgs.Cancel=$true;Show-Note 'Дождитесь завершения операции перед выходом.' $true}
})
Show-Installation
Show-Network
Show-Note 'Все игроки должны использовать одну версию. Перед общей игрой проверьте обновления.'
if ($Preview) {
    $form.ShowInTaskbar=$false
    $form.Opacity=0
    $form.Show()
    [Windows.Forms.Application]::DoEvents()
    $bitmap=New-Object Drawing.Bitmap($form.Width,$form.Height)
    $form.DrawToBitmap($bitmap,[Drawing.Rectangle]::new(0,0,$form.Width,$form.Height))
    $bitmap.Save($Preview,[Drawing.Imaging.ImageFormat]::Png)
    $bitmap.Dispose()
} else {
    $timer.Start()
    [void]$form.ShowDialog()
}
$timer.Dispose()
$form.Dispose()
