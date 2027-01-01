# Game Hub strategy tests for OpenWrt / Windows PowerShell 5.1+
[CmdletBinding()]
param(
    [ValidateSet('Install','Remove')][string]$Action='Install',
    [string]$Router='192.168.1.1',
    [ValidateRange(1,65535)][int]$Port=22
)
$ErrorActionPreference='Stop'
function Test-HubIPv4([string]$Value) {
    if ($Value -cnotmatch '\A(?:[0-9]{1,3}\.){3}[0-9]{1,3}\z') {return $false}
    foreach ($n in $Value.Split('.')) { if ([int]$n -gt 255 -or ([int]$n).ToString() -cne $n) {return $false} }
    return $true
}
if (!(Test-HubIPv4 $Router)) {throw 'Use the IPv4 address of your router.'}
$mode=$Action.ToLowerInvariant()
$body=@'
@SETUP@
'@
$body=$body.Replace('__ACTION__',$mode)
Write-Host "Game Hub strategy tests - $mode - $Router"
$ok=$false
$body | & ssh.exe -4 -T -p $Port -o ConnectTimeout=12 "root@$Router" "tr -d '\r' | sh -s" | ForEach-Object {
    if ($_ -ceq "STRATEGY-OK-$mode") { $ok=$true }
    Write-Host $_
}
if ($LASTEXITCODE -ne 0 -or !$ok) { throw 'Setup did not finish. See the OpenWrt message above.' }
if ($mode -eq 'install') { Write-Host 'LuCI > Services > Game Hub - Strategy Test. Refresh the page (Ctrl+F5).' }
