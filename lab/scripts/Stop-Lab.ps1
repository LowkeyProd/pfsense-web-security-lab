param([switch]$Force)
$ErrorActionPreference='Stop'
$labRoot=Split-Path -Parent $PSScriptRoot
$vmrun='C:\Program Files (x86)\VMware\VMware Workstation\vmrun.exe'
$keyPath=Join-Path $labRoot 'configs\lab_admin_ed25519'
$knownHostsPath=Join-Path $labRoot 'configs\known_hosts'
$tunnelRecord=Join-Path $labRoot 'configs\management-tunnel.json'
$sshCommon=@('-i',$keyPath,'-o',('UserKnownHostsFile="""'+$knownHostsPath+'"""'),'-o','BatchMode=yes','-o','ConnectTimeout=5')
$hadFailure=$false

function Get-RunningVMs{
    return @(& $vmrun list | Where-Object { $_ -match '\.vmx$' })
}

function Wait-VmStopped([string]$Vmx,[int]$TimeoutSeconds){
    $deadline=(Get-Date).AddSeconds($TimeoutSeconds)
    while((Get-Date) -lt $deadline){
        if((Get-RunningVMs) -notcontains $Vmx){return $true}
        Start-Sleep -Seconds 2
    }
    return ((Get-RunningVMs) -notcontains $Vmx)
}

function Stop-ManagementTunnel{
    $tunnels=@(Get-CimInstance Win32_Process -Filter "Name='ssh.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -like '*127.0.0.1:18022:10.10.20.10:22*' -and $_.CommandLine -like '*lab_admin_ed25519*' })
    foreach($t in $tunnels){
        Write-Output ('Stopping management SSH tunnel (PID '+$t.ProcessId+')...')
        Stop-Process -Id $t.ProcessId -Force -ErrorAction SilentlyContinue
    }
    if(Test-Path -LiteralPath $tunnelRecord){Remove-Item -LiteralPath $tunnelRecord -Force -ErrorAction SilentlyContinue}
}

function Get-ClientIP{
    $statePath=Join-Path $labRoot 'configs\lab-state.json'
    if(Test-Path -LiteralPath $statePath){
        $state=Get-Content -Raw -LiteralPath $statePath | ConvertFrom-Json
        if($state.client){return $state.client}
    }
    $leasesPath='C:\ProgramData\VMware\vmnetdhcp.leases'
    if(Test-Path -LiteralPath $leasesPath){
        $leaseText=Get-Content -Raw -LiteralPath $leasesPath
        $m=@([regex]::Matches($leaseText,'(?s)lease (?<ip>[0-9.]+) \{(?<body>.*?)\}') | Where-Object { $_.Groups['body'].Value.Contains('00:50:56:20:10:50') }) | Select-Object -Last 1
        if($m){return $m.Groups['ip'].Value}
    }
    return $null
}

$webVmx=Join-Path $labRoot 'vms\websec-web\websec-web.vmx'
$clientVmx=Join-Path $labRoot 'vms\websec-client\websec-client.vmx'
$pfVmx=Join-Path $labRoot 'vms\websec-pfsense\websec-pfsense.vmx'

# 1. Stop web VM first while pfSense/tunnel are still up
if((Get-RunningVMs) -contains $webVmx){
    Write-Output 'Stopping websec-web (soft)...'
    $prevEA=$ErrorActionPreference; $ErrorActionPreference='Continue'
    & $vmrun -T ws stop $webVmx soft | Out-Null
    $ErrorActionPreference=$prevEA
    if(-not(Wait-VmStopped $webVmx 45)){
        Write-Output 'Soft stop timed out for websec-web; trying SSH poweroff via tunnel...'
        $prevEA=$ErrorActionPreference; $ErrorActionPreference='Continue'
        & ssh.exe @sshCommon -p 18022 -o HostKeyAlias=websec-web labadmin@127.0.0.1 'sudo /sbin/poweroff' 2>$null | Out-Null
        $ErrorActionPreference=$prevEA
        if(-not(Wait-VmStopped $webVmx 45)){
            if($Force){
                Write-Warning 'Forcing power off websec-web'
                & $vmrun -T ws stop $webVmx hard
            }else{
                Write-Warning 'Graceful stop failed for websec-web; left running (use -Force to hard stop)'
                $hadFailure=$true
            }
        }
    }
}

# 2. Stop project management SSH tunnel
Stop-ManagementTunnel

# 3. Stop client VM
if((Get-RunningVMs) -contains $clientVmx){
    Write-Output 'Stopping websec-client (soft)...'
    $prevEA=$ErrorActionPreference; $ErrorActionPreference='Continue'
    & $vmrun -T ws stop $clientVmx soft | Out-Null
    $ErrorActionPreference=$prevEA
    if(-not(Wait-VmStopped $clientVmx 30)){
        $clientIP=Get-ClientIP
        if($clientIP){
            Write-Output ('Soft stop timed out for websec-client; trying SSH poweroff on '+$clientIP+'...')
            $prevEA=$ErrorActionPreference; $ErrorActionPreference='Continue'
            & ssh.exe @sshCommon ('labadmin@'+$clientIP) 'sudo /sbin/poweroff' 2>$null | Out-Null
            $ErrorActionPreference=$prevEA
            Wait-VmStopped $clientVmx 45 | Out-Null
        }
        if((Get-RunningVMs) -contains $clientVmx){
            if($Force){
                Write-Warning 'Forcing power off websec-client'
                & $vmrun -T ws stop $clientVmx hard
            }else{
                Write-Warning 'Graceful stop failed for websec-client; left running (use -Force to hard stop)'
                $hadFailure=$true
            }
        }
    }
}

# 4. Stop pfSense gracefully via SSH shutdown -p now (no confirmed VMware Tools)
if((Get-RunningVMs) -contains $pfVmx){
    Write-Output 'Stopping websec-pfsense via SSH (/sbin/shutdown -p now)...'
    $pfSshOk=$false
    $sock=[Net.Sockets.TcpClient]::new()
    try{$t=$sock.ConnectAsync('192.168.139.10',22);if($t.Wait(1500) -and $sock.Connected){$pfSshOk=$true}}catch{}finally{$sock.Dispose()}
    if($pfSshOk){
        $prevEA=$ErrorActionPreference; $ErrorActionPreference='Continue'
        & ssh.exe @sshCommon admin@192.168.139.10 '/sbin/shutdown -p now' 2>$null | Out-Null
        $sshCode=$LASTEXITCODE
        $ErrorActionPreference=$prevEA
        if($sshCode -notin @(0,255)){
            Write-Warning ('Unexpected SSH shutdown exit code for pfSense: '+$sshCode)
        }
        if(-not(Wait-VmStopped $pfVmx 90)){
            if($Force){
                Write-Warning 'Forcing power off websec-pfsense'
                & $vmrun -T ws stop $pfVmx hard
            }else{
                Write-Warning 'Graceful SSH shutdown timed out for websec-pfsense; left running (use -Force to hard stop)'
                $hadFailure=$true
            }
        }
    }else{
        Write-Output 'pfSense SSH unreachable; trying vmrun soft stop...'
        $prevEA=$ErrorActionPreference; $ErrorActionPreference='Continue'
        & $vmrun -T ws stop $pfVmx soft | Out-Null
        $ErrorActionPreference=$prevEA
        if(-not(Wait-VmStopped $pfVmx 60)){
            if($Force){
                Write-Warning 'Forcing power off websec-pfsense'
                & $vmrun -T ws stop $pfVmx hard
            }else{
                Write-Warning 'Graceful stop failed for websec-pfsense; left running (use -Force to hard stop)'
                $hadFailure=$true
            }
        }
    }
}

if($hadFailure){exit 1}
Write-Output 'All project VMs stopped cleanly.'
