param([switch]$IncludeFirewall)
$ErrorActionPreference='Stop'
$labRoot=Split-Path -Parent $PSScriptRoot
$env:TEMP=Join-Path $labRoot 'tmp'
$env:TMP=$env:TEMP
$vmrun='C:\Program Files (x86)\VMware\VMware Workstation\vmrun.exe'
$statePath=Join-Path $labRoot 'configs\lab-state.json'
$state=if(Test-Path -LiteralPath $statePath){Get-Content -Raw -LiteralPath $statePath|ConvertFrom-Json}else{$null}
$keyPath=Join-Path $labRoot 'configs\lab_admin_ed25519'
$knownHostsPath=Join-Path $labRoot 'configs\known_hosts'
$sshCommon=@('-i',$keyPath,'-o',('UserKnownHostsFile="""'+$knownHostsPath+'"""'),'-o','BatchMode=yes','-o','ConnectTimeout=5')

function Get-RunningVMs{
    return @(& $vmrun list | Where-Object { $_ -match '\.vmx$' })
}

function Start-ProjectVM([string]$Role){
    $vmx=Join-Path $labRoot ('vms\websec-'+$Role+'\websec-'+$Role+'.vmx')
    if(-not(Test-Path -LiteralPath $vmx)){throw ('VM is not prepared: '+$vmx)}
    if((Get-RunningVMs) -contains $vmx){
        Write-Output ('VM already running: websec-'+$Role)
        return
    }
    Write-Output ('Starting websec-'+$Role+'...')
    & $vmrun -T ws start $vmx nogui
    if($LASTEXITCODE -ne 0){throw ('Failed to start '+$Role)}
}

function Wait-TcpPort([string]$HostName,[int]$Port,[int]$TimeoutSeconds,[string]$Label){
    $deadline=(Get-Date).AddSeconds($TimeoutSeconds)
    while((Get-Date) -lt $deadline){
        $sock=[Net.Sockets.TcpClient]::new()
        try{
            $task=$sock.ConnectAsync($HostName,$Port)
            if($task.Wait(1000) -and $sock.Connected){Write-Output ($Label+' is reachable.');return}
        }catch{}finally{$sock.Dispose()}
        Start-Sleep -Seconds 2
    }
    throw ('Timed out waiting for '+$Label+' ('+$HostName+':'+$Port+')')
}

$useFirewall=($IncludeFirewall -or ($state -and $state.firewall_installed))
if($useFirewall){
    Start-ProjectVM 'pfsense'
    $mgmt=if($state -and $state.management){$state.management}else{'192.168.139.10'}
    Wait-TcpPort $mgmt 22 120 'pfSense SSH'
}

Start-ProjectVM 'web'
Start-ProjectVM 'client'

if($state -and $state.web_in_dmz){
    & (Join-Path $PSScriptRoot 'Start-ManagementTunnel.ps1')

    Write-Output 'Waiting for web VM SSH via management tunnel...'
    $deadline=(Get-Date).AddSeconds(90)
    $webReady=$false
    while((Get-Date) -lt $deadline){
        $prevEA=$ErrorActionPreference; $ErrorActionPreference='Continue'
        & ssh.exe @sshCommon -p 18022 -o HostKeyAlias=websec-web labadmin@127.0.0.1 'echo WEB_READY' 2>$null | Out-Null
        $code=$LASTEXITCODE
        $ErrorActionPreference=$prevEA
        if($code -eq 0){$webReady=$true;break}
        Start-Sleep -Seconds 2
    }
    if(-not $webReady){throw 'Timed out waiting for web VM SSH via tunnel'}

    Write-Output 'Waiting for WAF service on 10.10.20.10:8080...'
    $deadline=(Get-Date).AddSeconds(60)
    $wafReady=$false
    while((Get-Date) -lt $deadline){
        $prevEA=$ErrorActionPreference; $ErrorActionPreference='Continue'
        & ssh.exe @sshCommon -p 18022 -o HostKeyAlias=websec-web labadmin@127.0.0.1 'curl -fsS --max-time 2 http://10.10.20.10:8080/ >/dev/null' 2>$null | Out-Null
        $code=$LASTEXITCODE
        $ErrorActionPreference=$prevEA
        if($code -eq 0){$wafReady=$true;break}
        Start-Sleep -Seconds 2
    }
    if(-not $wafReady){throw 'Timed out waiting for WAF HTTP endpoint on web VM'}
}

# Wait for client SSH
$leasesPath='C:\ProgramData\VMware\vmnetdhcp.leases'
Write-Output 'Waiting for client VM SSH...'
$deadline=(Get-Date).AddSeconds(90)
$clientReady=$false
while((Get-Date) -lt $deadline){
    $candidates=@()
    if(Test-Path -LiteralPath $leasesPath){
        $leaseText=Get-Content -Raw -LiteralPath $leasesPath
        $matches=[regex]::Matches($leaseText,'(?s)lease (?<ip>[0-9.]+) \{(?<body>.*?)\}')
        foreach($m in $matches){
            if($m.Groups['body'].Value.Contains('00:50:56:20:10:50')){$candidates+=$m.Groups['ip'].Value}
        }
    }
    if($candidates.Count -gt 0){
        $lastIp=$candidates[-1]
        $prevEA=$ErrorActionPreference; $ErrorActionPreference='Continue'
        & ssh.exe @sshCommon ('labadmin@'+$lastIp) 'echo CLIENT_READY' 2>$null | Out-Null
        $code=$LASTEXITCODE
        $ErrorActionPreference=$prevEA
        if($code -eq 0){$clientReady=$true;break}
    }
    Start-Sleep -Seconds 2
}
if(-not $clientReady){throw 'Timed out waiting for client VM SSH'}

if($useFirewall){
    & (Join-Path $PSScriptRoot 'Sync-LabNetwork.ps1')
}
Write-Output 'WebSec lab startup complete.'
