$ErrorActionPreference='Stop'
$labRoot=Split-Path -Parent $PSScriptRoot
$existing=@(Get-CimInstance Win32_Process -Filter "Name='ssh.exe'"|Where-Object{$_.CommandLine -like '*127.0.0.1:18022:10.10.20.10:22*' -and $_.CommandLine -like '*lab_admin_ed25519*'})
if($existing.Count -gt 1){throw 'More than one project management tunnel found'}
if($existing.Count -eq 1){$tunnelPid=$existing[0].ProcessId}else{
    if(Get-NetTCPConnection -LocalPort 18022 -State Listen -ErrorAction SilentlyContinue){throw 'Port 18022 is in use by another process'}
    $ready=$false
    for($attempt=0;$attempt -lt 45;$attempt++){
        $socket=[Net.Sockets.TcpClient]::new()
        try{$task=$socket.ConnectAsync('192.168.139.10',22);if($task.Wait(700) -and $socket.Connected){$ready=$true;break}}catch{}finally{$socket.Dispose()}
        Start-Sleep -Seconds 1
    }
    if(-not $ready){throw 'pfSense SSH is not ready; wait for the firewall to boot and retry'}
    $start=[Diagnostics.ProcessStartInfo]::new('C:\Windows\System32\OpenSSH\ssh.exe')
    $start.UseShellExecute=$false
    $start.CreateNoWindow=$true
    $keyPath=Join-Path $labRoot 'configs\lab_admin_ed25519'
    $knownHostsPath=Join-Path $labRoot 'configs\known_hosts'
    $start.Arguments="-N -i `"$keyPath`" -o `"UserKnownHostsFile=\`"$knownHostsPath\`"`" -o BatchMode=yes -o ExitOnForwardFailure=yes -o ServerAliveInterval=20 -o ServerAliveCountMax=3 -L 127.0.0.1:18022:10.10.20.10:22 admin@192.168.139.10"
    $process=[Diagnostics.Process]::Start($start)
    Start-Sleep -Milliseconds 500
    if($process.HasExited){throw 'Management SSH tunnel failed to start'}
    $tunnelPid=$process.Id
}
@{pid=$tunnelPid;local='127.0.0.1:18022';target='10.10.20.10:22';via='192.168.139.10'}|ConvertTo-Json|Set-Content -Encoding utf8 -LiteralPath (Join-Path $labRoot 'configs\management-tunnel.json')
Write-Output 'Management tunnel ready: localhost:18022 -> pfSense -> web SSH (DMZ).'
