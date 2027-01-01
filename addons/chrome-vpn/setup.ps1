#Requires -Version 5.1
[CmdletBinding()]
param(
    [ValidateSet('Install','Check','Remove','Local')]
    [string]$Action='Install',
    [switch]$NoShortcut
)
$ErrorActionPreference='Stop'
$bridge=@DUAL@
if($bridge){$NoShortcut=$true}
$root=Join-Path $env:LOCALAPPDATA 'GameHub'
$extension=Join-Path $root 'ChromeVPN'
$standalone=Join-Path $root 'ChromeStandalone'
$marker='gamehub-owner.txt'
$owner='Game Hub Chrome VPN v1'
if($bridge){
    $extension=Join-Path $root 'ChromeBridge'
    $owner='Game Hub Chrome Bridge v1'
}
$files=@('manifest.json','worker.js','popup.js','popup.css','popup.html','icon16.png','icon32.png','icon48.png','icon128.png',$marker)
function Assert-Directory([string]$Path) {
    if(Test-Path -LiteralPath $Path) {
        $item=Get-Item -Force -LiteralPath $Path
        if(!$item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){
            throw "Unexpected directory or link $Path"
        }
    }
}
function Assert-Ownership {
    Assert-Directory $root
    Assert-Directory $extension
    if(!(Test-Path -LiteralPath $extension)){return}
    foreach($item in Get-ChildItem -LiteralPath $extension -Force){
        if($item.PSIsContainer -or ($item.Name -notin $files) -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){
            throw "Unrecognized file in $extension. Left untouched."
        }
    }
    $tag=Join-Path $extension $marker
    if(!(Test-Path -LiteralPath $tag) -or ([IO.File]::ReadAllText($tag) -cne $owner)){throw "Unrecognized folder $extension. Left untouched."}
}
function Prepare-Extension([string]$Stage) {
    $payload=@'
@EXT@
'@
    $bytes=[Convert]::FromBase64String($payload)
    $sha=[Security.Cryptography.SHA256]::Create()
    try{$hash=[BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','')}finally{$sha.Dispose()}
    if($hash -ne '@ZIPHASH@'){throw 'Damaged extension package. Download the installer again.'}
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [void][IO.Directory]::CreateDirectory($Stage)
    $archive=Join-Path $Stage 'ext.zip'
    [IO.File]::WriteAllBytes($archive,$bytes)
    $next=Join-Path $Stage 'next'
    [IO.Compression.ZipFile]::ExtractToDirectory($archive,$next)
    [IO.File]::WriteAllText((Join-Path $next $marker),$owner)
    foreach($f in $files){
        if(![IO.File]::Exists((Join-Path $next $f))){throw 'Missing extension file.'}
    }
}
function Publish-Extension([string]$Stage){
    Assert-Ownership
    $previous=Join-Path $Stage 'previous'
    $next=Join-Path $Stage 'next'
    if(Test-Path -LiteralPath $extension){[IO.Directory]::Move($extension,$previous)}
    try{[IO.Directory]::Move($next,$extension)}
    catch{
        if(Test-Path -LiteralPath $previous){[IO.Directory]::Move($previous,$extension)}
        throw
    }
}
function Update-Shortcut {
    if($NoShortcut){return}
    $desktop=[Environment]::GetFolderPath('DesktopDirectory')
    if(!$desktop -or !(Test-Path -LiteralPath $desktop)){Write-Warning 'Не найден рабочий стол. Пропускаю ярлык.';return}
    $path=Join-Path $desktop 'Chrome - Game Hub VPN.lnk'
    $shell=New-Object -ComObject WScript.Shell
    if((Test-Path -LiteralPath $path) -and ((Get-Item -Force -LiteralPath $path).Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Shortcut is a link.'}
    $link=$shell.CreateShortcut($path)
    $prefix='--user-data-dir="'+$standalone+'" '
    if((Test-Path -LiteralPath $path) -and !$link.Arguments.StartsWith($prefix)){throw 'Existing shortcut belongs to another app.'}
    if($Action -eq 'Remove'){
        if(Test-Path -LiteralPath $path){[IO.File]::Delete($path)}
        return
    }
    Assert-Directory $standalone
    $chrome=$null
    foreach($base in @($env:LOCALAPPDATA,$env:ProgramFiles,[Environment]::GetEnvironmentVariable('ProgramFiles(x86)'))){
        if($base){
            $candidate=Join-Path $base 'Google\Chrome\Application\chrome.exe'
            if([IO.File]::Exists($candidate)){$chrome=$candidate;break}
        }
    }
    if(!$chrome){throw 'Chrome отсутствует в стандартных папках.'}
    $link.TargetPath=$chrome
    $link.WorkingDirectory=[IO.Path]::GetDirectoryName($chrome)
    $link.IconLocation=$chrome+',0'
    $link.Description='Game Hub VPN | Отдельный профиль Chrome'
    $link.Arguments=$prefix+'--proxy-server="socks5://192.168.1.1:17891" --proxy-bypass-list="192.168.1.1" --host-resolver-rules="MAP * ~NOTFOUND, EXCLUDE 192.168.1.1, EXCLUDE localhost" --disable-quic --force-webrtc-ip-handling-policy=disable_non_proxied_udp --no-first-run --no-default-browser-check'
    $link.Save()
    Write-Host 'Создан ярлык Chrome - Game Hub VPN для отдельного профиля.'
}
function Invoke-Router {
    $body=@'
@SCRIPT@
'@
    $body=$body.Replace('__ACTION__',$Action.ToLowerInvariant())
    $remote='umask 077; f=$(mktemp /tmp/ghchrome.XXXXXX) || exit 1; trap ''rm -f $f'' EXIT; tr -d ''\r'' >$f && sh $f'
    $expected=if($Action -eq 'Remove'){'CHROME-REMOVED'}else{'CHROME-READY'}
    $ok=$false
    Write-Host "Game Hub Chrome VPN - $Action. Введи пароль SSH от OpenWrt, если потребуется."
    $body | & ssh.exe -4 -T -o ConnectTimeout=10 -o ServerAliveInterval=20 root@192.168.1.1 $remote | ForEach-Object {
        if($_ -ceq $expected){$ok=$true}
        Write-Host $_
    }
    if($LASTEXITCODE -ne 0 -or !$ok){throw 'Операция на роутере не завершена. См. сообщение SSH или STOP выше.'}
}
function Receive-Exact([IO.Stream]$Stream,[int]$Size){
    $buf=New-Object byte[] $Size
    $pos=0
    while($pos -lt $Size){
        $n=$Stream.Read($buf,$pos,$Size-$pos)
        if(!$n){throw 'Closed by router'}
        $pos+=$n
    }
    return ,$buf
}
function Test-Gateway([string]$Domain){
    $script:probe='NO-LISTENER'
    $client=New-Object Net.Sockets.TcpClient
    try{
        $a=$client.BeginConnect('192.168.1.1',17891,$null,$null)
        if(!$a.AsyncWaitHandle.WaitOne(3000)){return $false}
        $client.EndConnect($a)
        $script:probe='SOCKS-REFUSED'
        $stream=$client.GetStream()
        $stream.ReadTimeout=18000
        $stream.WriteTimeout=3000
        $stream.Write([byte[]](5,1,0),0,3)
        $answer=Receive-Exact $stream 2
        if($answer[0] -ne 5 -or $answer[1] -ne 0){return $false}
        $script:probe='EXIT-FAILED'
        $nameBytes=[Text.Encoding]::ASCII.GetBytes($Domain)
        $request=[byte[]](@(5,1,0,3,$nameBytes.Length)+$nameBytes+@(1,187))
        $stream.Write($request,0,$request.Length)
        $answer=Receive-Exact $stream 10
        if($answer[0] -ne 5 -or $answer[1] -ne 0){return $false}
        $script:probe='OK'
        return $true
    }catch{return $false}finally{$client.Close()}
}
$stage=$null
$published=$false
try{
    if($Action -ne 'Check'){Assert-Ownership}
    if($Action -in @('Install','Local')){
        [void][IO.Directory]::CreateDirectory($root)
        $stage=Join-Path $root ('stage-'+[Guid]::NewGuid().ToString('N'))
        Prepare-Extension $stage
    }
    $working=$false
    if($bridge -and $Action -in @('Install','Check')){
        Write-Host 'Проверяю прокси OpenWrt с этого ПК...'
        $working=Test-Gateway 'example.com'
        if(!$working -and $script:probe -eq 'EXIT-FAILED'){$working=Test-Gateway 'www.gstatic.com'}
        if(!$working){
            Write-Host $script:probe
            if($script:probe -eq 'EXIT-FAILED'){
                Write-Warning 'Роутер принял SOCKS5. Проверь подключение VPN в Game Hub.'
            }elseif($Action -eq 'Install'){
                Write-Host 'Установлю или обновлю службу прокси для текущего IP компьютера через SSH.'
                Invoke-Router
            }
        }
    }elseif($Action -ne 'Local'){Invoke-Router}
    if($Action -eq 'Remove'){
        if(Test-Path -LiteralPath $extension){
            Assert-Ownership
            foreach($f in $files){[IO.File]::Delete((Join-Path $extension $f))}
            [IO.Directory]::Delete($extension)
        }
        try{Update-Shortcut}catch{Write-Warning $_.Exception.Message}
        Write-Host 'Удали расширение из профилей через chrome://extensions/. Данные Chrome сохранены.'
        return
    }
    if($stage){
        Publish-Extension $stage
        $published=$true
        try{Update-Shortcut}catch{Write-Warning ("Ярлык пропущен. "+$_.Exception.Message)}
    }
    if($Action -ne 'Local'){
        if(!$working -and (!$bridge -or ($Action -eq 'Install' -and $script:probe -ne 'EXIT-FAILED'))){
            $working=(Test-Gateway 'example.com') -or (Test-Gateway 'www.gstatic.com')
        }
        if($working){
            Write-Host 'BROWSER-VPN-OK  PC -> OpenWrt -> pzawg -> TCP 443'
        }else{
            $msg=switch($script:probe){
                'NO-LISTENER' {'NO-LISTENER. С ПК недоступен порт 17891. Проверь основную домашнюю сеть и службу ghchrome.'}
                'SOCKS-REFUSED' {'SOCKS-REFUSED. Роутер закрыл соединение. Проверь IP компьютера и доступ к службе ghchrome.'}
                default {'EXIT-FAILED. Прокси отвечает, но выход не подтверждён. Проверь туннель pzawg в Game Hub.'}
            }
            if($Action -eq 'Check'){throw $msg}
            Write-Warning $msg
        }
    }
    if($stage){
        if($bridge){Write-Host 'Отключи старые расширения Game Hub для прокси. Открой обычный Chrome.'}
        Write-Host 'В каждом нужном профиле открой chrome://extensions/ и включи режим разработчика.'
        Write-Host 'Нажми «Загрузить распакованное расширение» и выбери папку'
        Write-Host $extension -ForegroundColor Cyan
        if($bridge){Write-Host 'Для работы без приложения на ПК выбери «Роутер».'}
        Write-Host 'Закрепи Game Hub на панели и включи VPN. При обновлении нажми «Обновить» на карточке расширения.'
    }
}finally{
    if($stage -and (Test-Path -LiteralPath $stage) -and !(Test-Path -LiteralPath (Join-Path $stage 'previous') -PathType Container)){
        Remove-Item -LiteralPath $stage -Force -Recurse
    }elseif($stage -and $published){
        Remove-Item -LiteralPath $stage -Force -Recurse
    }
}
