param([int]$MaxSteps=18)
$ErrorActionPreference='Stop'
$labRoot=Split-Path -Parent $PSScriptRoot
$config=Get-Content -Raw -LiteralPath (Join-Path $labRoot 'configs\serial-credentials.json')|ConvertFrom-Json
$uri='http://127.0.0.1:'+$config.port
$headers=@{Authorization=('Bearer '+$config.token)}
for($step=0;$step -lt $MaxSteps;$step++){
    $response=Invoke-RestMethod -Uri $uri -Headers $headers
    $raw=$response.raw
    $starts=[regex]::Matches($raw,'\x1B\[H\x1B\[2J')
    if($starts.Count){$raw=$raw.Substring($starts[-1].Index)}
    $screen=$raw -replace '\x1B\[[0-?]*[ -/]*[@-~]','' -replace '\x1B\([A-Z0-9]',''
    $action=$null;$label=$null
    if($screen -match 'Last Chance!|destroy.*contents'){
        Write-Output 'STOP: Explicit disk confirmation requires separate review.';Write-Output $screen;break
    }elseif($screen -match 'Do you want to restart the installation'){$label='Restart';$action="`r"}
    elseif($screen -match 'Copyright and Distribution Notice'){$label='License';$action="`r"}
    elseif($screen -match 'Welcome to pfSense!' -and $screen -match 'Rescue Shell'){$label='Install';$action="`r"}
    elseif($screen -match 'Network Installation'){$label='Network setup';$action="`r"}
    elseif($screen -match 'WAN Interface Assignment' -and $screen -match 'em0 00:50:56:20:00:10'){$label='WAN em0';$action="`r"}
    elseif($screen -match 'WAN \(em0\) Network Mode Setup' -and $screen -match 'DHCP \(client\)'){$label='WAN DHCP';$action="`r"}
    elseif($screen -match 'LAN Interface Assignment' -and $screen -match 'em1 00:50:56:20:00:30'){$label='LAN em1';$action="$([char]27)OB`r"}
    elseif($screen -match 'LAN \(em1\) Network Mode Setup' -and $screen -match '192.168.139.10/24' -and $screen -match 'DHCPD Enabled\s+false'){$label='LAN validated';$action="`r"}
    elseif($screen -match 'Interface Assignment and Configuration' -and $screen -match 'LAN em1' -and $screen -match 'WAN em0'){$label='Confirm interfaces';$action="`r"}
    elseif($screen -match 'Active Subscription Validation' -and $screen -match "\[\s*Install CE\s*\]"){$label='Install CE';$action="`r"}
    elseif($screen -match 'Installation Options' -and $screen -match 'ZFS \(recommended default\)'){$label='ZFS GPT';$action="`r"}
    elseif($screen -match 'ZFS Virtual Device Type Configuration' -and $screen -match 'stripe'){$label='Single disk stripe';$action="`r"}
    elseif($screen -match 'Disk Selection' -and $screen -match '\[X\] da0 20G <VMware'){$label='Own 20GB disk da0';$action="`r"}
    elseif($screen -match 'Connectivity Check|Requirements Check|Probing devices'){
        Write-Output 'Waiting for installer background operation.';break
    }else{Write-Output 'STOP: Unhandled screen; no input sent.';Write-Output $screen;break}
    Write-Output ('Observed -> '+$label)
    Invoke-RestMethod -Method Post -Uri $uri -Headers $headers -ContentType 'application/json' -Body (@{text=$action;clear=$true}|ConvertTo-Json -Compress)|Out-Null
    Start-Sleep -Milliseconds 800
}
