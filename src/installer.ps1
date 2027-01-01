# Game Hub 1.3.3 Portable / OpenWrt. Windows PowerShell 5.1+ and OpenSSH.
[CmdletBinding()]
param(
    [ValidateSet('Check','Install','Rebind','Remove','Upgrade','Rollback')][string]$Action='Install',
    [string]$Router='192.168.1.1',
    [ValidateRange(1,65535)][int]$Port=22,
    [string]$ClientIP='auto',
    [string]$Lan='auto',
    [string]$Wan='auto',
    [string]$Storage='auto'
)
$ErrorActionPreference='Stop'
function Test-HubIPv4([string]$Value) {
    if ($Value -cnotmatch '\A(?:[0-9]{1,3}\.){3}[0-9]{1,3}\z') {return $false}
    foreach ($n in $Value.Split('.')) { if ([int]$n -gt 255 -or ([int]$n).ToString() -cne $n) {return $false} }
    return $true
}
if (!(Test-HubIPv4 $Router)) {throw 'Use the IPv4 address of your router.'}
if ($ClientIP -cne 'auto' -and !(Test-HubIPv4 $ClientIP)) {throw 'ClientIP must be an IPv4 address.'}
foreach ($dev in @($Lan,$Wan)) {
    if ($dev -cnotmatch '\A[A-Za-z0-9_][A-Za-z0-9_.-]{0,14}\z') {throw 'Invalid Linux interface name.'}
}
if ($Storage -cnotmatch '\A(auto|internal|ram|/mnt/[A-Za-z0-9_][A-Za-z0-9_.-]{0,47})\z') {
    throw 'Storage must be auto, internal, ram, or a mounted ext4 volume such as /mnt/usb.'
}
$mode=$Action.ToLowerInvariant()
$body=@'
@SHELL@
'@
$body=$body.Replace('__ACTION__',$mode).Replace('__CLIENT__',$ClientIP).Replace('__LAN__',$Lan).Replace('__WAN__',$Wan).Replace('__STORE__',$Storage)
Write-Host "Game Hub 1.3.3 Portable - $mode - $Router"
Write-Host 'Use the router SSH password if prompted. Do not close this window.'
$ok=$false
$body | & ssh.exe -4 -T -p $Port -o ConnectTimeout=12 -o ServerAliveInterval=20 -o ServerAliveCountMax=5 "root@$Router" "tr -d '\r' | sh -s" | ForEach-Object {
    if ($_ -ceq "HUB-OK-$mode") { $ok=$true }
    Write-Host $_
}
if ($LASTEXITCODE -ne 0 -or !$ok) {throw 'Not completed. See the router message above.'}
if ($mode -in 'install','upgrade','rollback','rebind') {
    Write-Host 'Open LuCI > Services > Game Hub (Ctrl+F5).'
    Write-Host "http://$Router/cgi-bin/luci/admin/services/gamehub"
}
