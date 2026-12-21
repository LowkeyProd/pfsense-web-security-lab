param(
    [ValidateSet('web','client','firewall')][string]$Role = 'web',
    [string]$Command
)
$ErrorActionPreference='Stop'
$labRoot=Split-Path -Parent $PSScriptRoot
$knownHostsPath=Join-Path $labRoot 'configs\known_hosts'
$sshArgs=@('-i',(Join-Path $labRoot 'configs\lab_admin_ed25519'),'-o',('UserKnownHostsFile="""'+$knownHostsPath+'"""'),'-o','StrictHostKeyChecking=accept-new','-o','ConnectTimeout=10')
$statePath=Join-Path $labRoot 'configs\lab-state.json'
$state=if(Test-Path -LiteralPath $statePath){Get-Content -Raw -LiteralPath $statePath|ConvertFrom-Json}else{$null}
if($Role -eq 'firewall'){
    $target='admin@192.168.139.10'
}elseif($Role -eq 'web' -and $state.web_in_dmz){
    if($Command){& (Join-Path $PSScriptRoot 'Start-ManagementTunnel.ps1') | Out-Null}else{& (Join-Path $PSScriptRoot 'Start-ManagementTunnel.ps1')}
    $sshArgs+=@('-p','18022','-o','HostKeyAlias=websec-web')
    $target='labadmin@127.0.0.1'
}else{
$mac=if($Role -eq 'web'){'00:50:56:20:10:10'}else{'00:50:56:20:10:50'}
$leaseText=Get-Content -Raw -LiteralPath 'C:\ProgramData\VMware\vmnetdhcp.leases'
$leases=[regex]::Matches($leaseText,'(?s)lease (?<ip>[0-9.]+) \{(?<body>.*?)\}')
$lease=@($leases | Where-Object {$_.Groups['body'].Value.Contains($mac)}) | Select-Object -Last 1
if(-not $lease){throw ('No DHCP lease found for '+$Role+'; check VM power and network')}
$address=$lease.Groups['ip'].Value
$target='labadmin@'+$address
}
if($Command){$sshArgs+=@('-o','BatchMode=yes',$target,$Command)}else{$sshArgs+=$target}
& ssh.exe @sshArgs
exit $LASTEXITCODE
