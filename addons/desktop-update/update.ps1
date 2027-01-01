#Requires -Version 5.1
[CmdletBinding()]
param([ValidateSet('Update','Browser','Rollback')][string]$Action='Update')
$ErrorActionPreference='Stop'
@EXTENSION@
function Invoke-GameHub([string]$Mode) {
    $body=@'
@SHELL@
'@
    $body=$body.Replace('__ACTION__',$Mode)
    $ok=$false
    Write-Host "Game Hub 1.3.3 / $Mode - OpenWrt 192.168.1.1. Enter your SSH password when prompted."
    $body | & ssh.exe -4 -T -o ConnectTimeout=12 -o ServerAliveInterval=20 -o ServerAliveCountMax=5 root@192.168.1.1 "tr -d '\r' | sh -s" | ForEach-Object {
        if($_ -ceq "DESKTOP-OK-$Mode"){$ok=$true}
        Write-Host $_
    }
    if($LASTEXITCODE -ne 0 -or !$ok){throw 'See the router message above. Chrome files were not replaced.'}
}
$backup=Join-Path $root 'ChromeBridge-before-1.2'
Assert-Ownership
Assert-Directory $backup
$stage=Join-Path $root ('update-'+[Guid]::NewGuid().ToString('N'))
if($Action -eq 'Rollback'){
    if(Test-Path -LiteralPath $backup){
        $current=$extension
        try{$extension=$backup; Assert-Ownership}finally{$extension=$current}
    }
    Invoke-GameHub 'rollback'
    if(Test-Path -LiteralPath $backup){
        $holding=Join-Path $root ('ChromeBridge-saved-'+[Guid]::NewGuid().ToString('N'))
        if(Test-Path -LiteralPath $extension){[IO.Directory]::Move($extension,$holding)}
        try{[IO.Directory]::Move($backup,$extension)}
        catch{if(Test-Path -LiteralPath $holding){[IO.Directory]::Move($holding,$extension)};throw}
        Write-Host 'Restored the previous Chrome folder. Reload the extension in each profile.'
    }
    return
}
try{
    Prepare-Extension $stage
    if($Action -eq 'Update'){Invoke-GameHub 'upgrade'}
    Publish-Extension $stage
    $old=Join-Path $stage 'previous'
    if(Test-Path -LiteralPath $old){
        if(!(Test-Path -LiteralPath $backup)){
            [IO.Directory]::Move($old,$backup)
        }else{
            $same=$true
            foreach($f in $files){
                $a=Join-Path $old $f
                if(!(Test-Path -LiteralPath $a) -or (Get-FileHash -LiteralPath $a).Hash -ne (Get-FileHash -LiteralPath (Join-Path $extension $f)).Hash){$same=$false;break}
            }
            if($same){Remove-Item -Recurse -Force -LiteralPath $old}
            else{[IO.Directory]::Move($old,(Join-Path $root ('ChromeBridge-saved-'+[Guid]::NewGuid().ToString('N'))))}
        }
    }
    Write-Host "CHROME-OK 1.2.0 - $extension"
    Write-Host 'Reload Game Hub in chrome://extensions in each profile. Allow access to the router.'
    Write-Host 'Sign in to LuCI, open Services > Game Hub (Ctrl+F5) and keep that tab open for country selection.'
}finally{
    if((Test-Path -LiteralPath $stage) -and !(Test-Path -LiteralPath (Join-Path $stage 'previous'))){
        Remove-Item -Recurse -Force -LiteralPath $stage
    }
}
