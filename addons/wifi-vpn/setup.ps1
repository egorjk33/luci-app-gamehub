# Install the Premium add-on for an existing Game Hub and pzawg Wi-Fi.
[CmdletBinding()]
param(
  [ValidateSet('Install','Remove')][string]$Action='Install',
  [string]$Router='192.168.1.1',
  [switch]$FromConfig, [switch]$Link, [switch]$Check,
  [string]$ConfigPath
)
$ErrorActionPreference='Stop'
if ($Router -notmatch '^(?:[0-9]{1,3}\.){3}[0-9]{1,3}$'){throw 'Use the LAN IPv4 address of your router.'}
foreach($n in $Router.Split('.')){if([int]$n -gt 255 -or ([int]$n).ToString() -ne $n){throw 'Invalid router address.'}}
if(($FromConfig -and $Link) -or ($Action -eq 'Remove' -and ($Link -or $FromConfig))){throw 'Choose only one of -Link, -FromConfig or -Action Remove.'}
if($Check){
  if($FromConfig -or $Link -or $Action -eq 'Remove'){throw 'Use -Check on its own.'}
  Write-Host 'Checking the installed Premium gateway client. No subscription key will be read.'
  & ssh.exe -4 -T -o ConnectTimeout=10 root@$Router '/usr/libexec/gamehub-amz check'
  exit $LASTEXITCODE
}
$token='-'
if($FromConfig){
  # Windows PowerShell 5.1 can bind parameter defaults before the script root is set.
  if([string]::IsNullOrWhiteSpace($ConfigPath)){
    $scriptFile=$MyInvocation.MyCommand.Path
    if([string]::IsNullOrWhiteSpace($scriptFile)){throw 'Use -File to run the installer or supply -ConfigPath.'}
    $ConfigPath=[IO.Path]::Combine([IO.Path]::GetDirectoryName($scriptFile),'DE.conf')
  }
  if(!(Test-Path -LiteralPath $ConfigPath -PathType Leaf)){throw 'Place DE.conf next to this script or use -Link.'}
  $contents=[IO.File]::ReadAllText((Get-Item -LiteralPath $ConfigPath).FullName)
  $hit=[regex]::Match($contents,'(?im)^[ \t]*[#;][^\r\n]*?(vpn://[A-Za-z0-9_+/=-]{20,16378})')
  if(!$hit.Success){throw 'No Premium link found in the comments. Use -Link instead.'}
  $token=$hit.Groups[1].Value
  $contents=$hit=$null
}
if($Link){
  $secure=Read-Host 'Paste the Amnezia Premium vpn:// key (hidden)' -AsSecureString
  $ptr=[Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
  try{$token=[Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr).Trim()}
  finally{[Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr);$secure.Dispose()}
}
if(($Link -or $FromConfig) -and $token -cnotmatch '^vpn://[A-Za-z0-9_+/=-]{20,16378}$'){throw 'Expected one Amnezia Premium vpn:// key.'}
$body=@'
@SCRIPT@
'@
$body=$body.Replace('__ACTION__',$Action.ToLowerInvariant())
# Read the first line into a shell variable. Only the installer is staged in tmpfs.
$remote='umask 077; ulimit -c 0; IFS= read -r secret || exit 1; f=$(mktemp /tmp/ghwifi.XXXXXX) || exit 1; trap ''rm -f "$f"'' EXIT; tr -d ''\r'' >"$f" && sh "$f" || exit 1; case "$secret" in vpn://*) printf ''%s'' "$secret" | /usr/libexec/gamehub-amz link;; esac'
$ok=$false
$linked=$false
Write-Host "Game Hub Premium 1.2 - $Action. Enter the OpenWrt SSH password."
try{
  ($token+"`n"+$body) | & ssh.exe -4 -T -o ConnectTimeout=10 -o ServerAliveInterval=20 root@$Router $remote | ForEach-Object {
    if($_ -ceq 'WIFI-READY' -or $_ -ceq 'WIFI-REMOVED'){$ok=$true}
    if($_ -ceq 'WIFI-READY' -and ($Link -or $FromConfig)){Write-Host 'Loading countries. Allow up to two minutes for Amnezia gateway failover.'}
    if($_ -ceq 'Premium: linked'){$linked=$true}
    if($_ -in @('Premium: forbidden','Premium: denied')){Write-Host 'Access denied. This does not confirm that the key expired. No retry was made.'}
    Write-Host $_
  }
  $rc=$LASTEXITCODE
}finally{$token=$null}
if(!$ok){Write-Host 'Installation did not complete. See the SSH or STOP message above.';exit 1}
if($Action -eq 'Install'){Write-Host 'Refresh Game Hub (Ctrl+F5): /cgi-bin/luci/admin/services/gamehub'}
if(($FromConfig -or $Link) -and !$linked){Write-Host 'Panel installed. Linking failed. The current VPN profile has not been replaced.';exit 1}
if($rc -ne 0){exit 1}
if($linked){Write-Host 'Select an AmneziaWG country in Game Hub to apply it. No tunnel was changed by this installer.'}
