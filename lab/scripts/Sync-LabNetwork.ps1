$ErrorActionPreference='Stop'
$labRoot=Split-Path -Parent $PSScriptRoot
$statePath=Join-Path $labRoot 'configs\lab-state.json'
$credsPath=Join-Path $labRoot 'configs\pfsense-credentials.json'
$keyPath=Join-Path $labRoot 'configs\lab_admin_ed25519'
$knownHostsPath=Join-Path $labRoot 'configs\known_hosts'
$leasesPath='C:\ProgramData\VMware\vmnetdhcp.leases'
$sshCommon=@('-i',$keyPath,'-o',('UserKnownHostsFile="""'+$knownHostsPath+'"""'),'-o','BatchMode=yes','-o','ConnectTimeout=10')

function Test-TcpPort([string]$HostName,[int]$Port,[int]$TimeoutMs=700){
    $client=[Net.Sockets.TcpClient]::new()
    try{
        $task=$client.ConnectAsync($HostName,$Port)
        return ($task.Wait($TimeoutMs) -and $client.Connected)
    }catch{return $false}finally{$client.Dispose()}
}

function Get-LeaseIPs([string]$Mac){
    if(-not(Test-Path -LiteralPath $leasesPath)){return @()}
    $leaseText=Get-Content -Raw -LiteralPath $leasesPath
    $matches=[regex]::Matches($leaseText,'(?s)lease (?<ip>[0-9.]+) \{(?<body>.*?)\}')
    $ips=@()
    foreach($m in $matches){
        if($m.Groups['body'].Value -match [regex]::Escape($Mac)){
            $ips+=$m.Groups['ip'].Value
        }
    }
    return $ips
}

$state=if(Test-Path -LiteralPath $statePath){Get-Content -Raw -LiteralPath $statePath | ConvertFrom-Json}else{[pscustomobject]@{}}
$management=if($state.management){$state.management}else{'192.168.139.10'}
$web=if($state.web){$state.web}else{'10.10.20.10'}

# 1. Detect pfSense WAN IP via SSH ifconfig em0, fallback to VMware DHCP lease
$wanIP=$null
$pfSshReachable=Test-TcpPort $management 22 1000
if($pfSshReachable){
    try{
        $em0=(& ssh.exe @sshCommon ('admin@'+$management) 'ifconfig em0' 2>$null | Out-String)
        if($LASTEXITCODE -eq 0 -and $em0 -match 'inet\s+([0-9]+\.[0-9]+\.[0-9]+\.[0-9]+)'){
            $wanIP=$Matches[1]
        }
    }catch{}
}
if(-not $wanIP){
    $wanLeases=@(Get-LeaseIPs '00:50:56:20:00:10')
    if($wanLeases.Count -gt 0){$wanIP=$wanLeases[-1]}
}
if(-not $wanIP){$wanIP=$state.wan}
if(-not $wanIP){throw 'Could not determine pfSense WAN IP'}

# 2. Detect Client IP from DHCP leases (latest unique IP, preferring TCP/22 reachable)
$clientLeases=@(Get-LeaseIPs '00:50:56:20:10:50')
$clientIP=$null
if($clientLeases.Count -gt 0){
    $uniqueNewestFirst=@()
    for($i=$clientLeases.Count-1;$i -ge 0;$i--){
        if($uniqueNewestFirst -notcontains $clientLeases[$i]){$uniqueNewestFirst+=$clientLeases[$i]}
    }
    foreach($candidate in $uniqueNewestFirst){
        if(Test-TcpPort $candidate 22 800){$clientIP=$candidate;break}
    }
    if(-not $clientIP){$clientIP=$uniqueNewestFirst[0]}
}
if(-not $clientIP){$clientIP=$state.client}
if(-not $clientIP){throw 'Could not determine client DHCP IP'}

# 3. Update lab-state.json
$newState=[ordered]@{
    client=$clientIP
    management=$management
    firewall_installed=[bool]$state.firewall_installed
    web=$web
    wan=$wanIP
    web_in_dmz=[bool]$state.web_in_dmz
    updated_at=(Get-Date).ToString('o')
}
$newState | ConvertTo-Json | Set-Content -Encoding utf8 -LiteralPath $statePath

# 4. Update pfsense-credentials.json client_ip if changed (preserve admin_password)
$credsUpdated=$false
if(Test-Path -LiteralPath $credsPath){
    $creds=Get-Content -Raw -LiteralPath $credsPath | ConvertFrom-Json
    if($creds.client_ip -ne $clientIP){
        $creds.client_ip=$clientIP
        $creds | ConvertTo-Json | Set-Content -Encoding utf8 -LiteralPath $credsPath
        $credsUpdated=$true
    }
}

# 5. Sync LAB_CLIENTS alias on pfSense if reachable and out of date
$aliasStatus='skipped (pfSense SSH unreachable)'
if($pfSshReachable){
    $expectedAlias=$clientIP+' 192.168.190.1'
    $phpCheck="<?php require_once('config.inc'); `$a=config_get_path('aliases/alias',[]); foreach(`$a as `$x){if((`$x['name']??'')==='LAB_CLIENTS'){echo `$x['address']??'';break;}}"
    $b64Check=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($phpCheck))
    $currentAlias=(& ssh.exe @sshCommon ('admin@'+$management) ("echo "+$b64Check+" | /usr/bin/b64decode -r | /usr/local/bin/php") | Out-String).Trim()
    if($LASTEXITCODE -ne 0){throw 'Failed to query LAB_CLIENTS alias on pfSense'}
    if($currentAlias -eq $expectedAlias){
        $aliasStatus='up-to-date ('+$expectedAlias+')'
    }else{
        $phpUpdate="<?php require_once('config.inc'); require_once('filter.inc'); `$a=config_get_path('aliases/alias',[]); `$found=false; foreach(`$a as &`$x){if((`$x['name']??'')==='LAB_CLIENTS'){`$x['address']='$expectedAlias';`$found=true;break;}} unset(`$x); if(!`$found){throw new RuntimeException('LAB_CLIENTS alias not found');} config_set_path('aliases/alias',`$a); write_config('Sync LAB_CLIENTS DHCP IP'); filter_configure(); echo 'UPDATED';"
        $b64Update=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($phpUpdate))
        $updateOut=(& ssh.exe @sshCommon ('admin@'+$management) ("echo "+$b64Update+" | /usr/bin/b64decode -r | /usr/local/bin/php") | Out-String).Trim()
        if($LASTEXITCODE -ne 0 -or $updateOut -notmatch 'UPDATED'){throw ('Failed to update LAB_CLIENTS alias on pfSense: '+$updateOut)}
        $aliasStatus='updated ('+$currentAlias+' -> '+$expectedAlias+')'
    }
}

Write-Output ('Synced lab network state:')
Write-Output ('  pfSense WAN : '+$wanIP+' (http://'+$wanIP+'/ , https://'+$wanIP+'/)')
Write-Output ('  pfSense LAN : '+$management+' (https://'+$management+'/)')
Write-Output ('  Web DMZ     : '+$web)
Write-Output ('  Client      : '+$clientIP)
Write-Output ('  LAB_CLIENTS : '+$aliasStatus)
if($credsUpdated){Write-Output '  Updated client_ip in configs/pfsense-credentials.json'}
