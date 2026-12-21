param([string[]]$Modes=@('baseline','blocking','fixed','secure'))
$ErrorActionPreference='Stop'
$labRoot=Split-Path -Parent $PSScriptRoot
& (Join-Path $PSScriptRoot 'Start-ManagementTunnel.ps1')
& (Join-Path $PSScriptRoot 'Sync-LabNetwork.ps1')
$state=Get-Content -Raw -LiteralPath (Join-Path $labRoot 'configs\lab-state.json')|ConvertFrom-Json
$clientIP=$state.client
$wanIP=$state.wan
$managementIP=if($state.management){$state.management}else{'192.168.139.10'}
$run='end-to-end-'+(Get-Date).ToUniversalTime().ToString('yyyyMMddTHHmmssZ')
$local=Join-Path $labRoot ('evidence\'+$run)
New-Item -ItemType Directory -Force -Path $local|Out-Null
$knownHostsPath=Join-Path $labRoot 'configs\known_hosts'
$common=@('-i',(Join-Path $labRoot 'configs\lab_admin_ed25519'),'-o',('UserKnownHostsFile="""'+$knownHostsPath+'"""'),'-o','BatchMode=yes','-o','ConnectTimeout=10')
function Web([string]$command){
    & ssh.exe @common -p 18022 -o HostKeyAlias=websec-web labadmin@127.0.0.1 $command
    if($LASTEXITCODE -ne 0){throw ('Web command failed: '+$command)}
}
function Client([string]$command){
    & ssh.exe @common ('labadmin@'+$clientIP) $command
    if($LASTEXITCODE -ne 0){throw ('Client command failed: '+$command)}
}
function Firewall([string]$command){
    & ssh.exe @common ('admin@'+$managementIP) $command
    if($LASTEXITCODE -ne 0){throw ('Firewall command failed: '+$command)}
}
Firewall ("daemon -f -p /tmp/websec-wan-capture.pid -o /tmp/websec-wan-capture.log /usr/sbin/tcpdump -i em0 -U -s 0 -c 1500 -w /tmp/websec-wan.pcap 'host "+$clientIP+" and tcp and (port 80 or port 443 or port 8000)'")
Firewall "daemon -f -p /tmp/websec-dmz-capture.pid -o /tmp/websec-dmz-capture.log /usr/sbin/tcpdump -i em2 -U -s 0 -c 2000 -w /tmp/websec-dmz.pcap 'host 10.10.20.10 and tcp'"
$passed=$false
try{
    foreach($mode in $Modes){
        if($mode -notin @('baseline','blocking','fixed','secure')){throw 'Unknown test mode'}
        Write-Output ('Testing '+$mode+' through pfSense WAN '+$wanIP)
        Web ("bash /opt/websec-lab/Set-LabMode.sh "+$mode)
        Web 'for i in $(seq 1 30); do if curl -fsS --max-time 2 http://10.10.20.10:8080/ >/dev/null; then exit 0; fi; sleep 1; done; exit 1'
        Client ("bash ~/Test-WebLab.sh http://"+$wanIP+" evidence/"+$run+"/"+$mode)
        $expected=if($mode -in @('blocking','secure')){'200 200 403 403'}else{'200 200 200 200'}
        $actual=(Client ("awk '{print `$2}' evidence/"+$run+"/"+$mode+"/status.tsv | paste -sd ' ' -")|Out-String).Trim()
        if($actual -ne $expected){throw ('Unexpected HTTP statuses in '+$mode+': '+$actual)}
        if($mode -eq 'baseline'){
            Client ("grep -q 'Rows: 3' evidence/"+$run+"/baseline/sqli.html && grep -q '<script>' evidence/"+$run+"/baseline/xss.html")
        }
        if($mode -eq 'fixed'){
            Client ("grep -q 'Rows: 0' evidence/"+$run+"/fixed/sqli.html && grep -q '&lt;script&gt;' evidence/"+$run+"/fixed/xss.html")
        }
        Web ("cd /opt/websec-lab && mkdir -p evidence/"+$run+"/"+$mode+" && sudo docker compose logs --no-color waf > evidence/"+$run+"/"+$mode+"/waf.log && sudo docker compose logs --no-color app > evidence/"+$run+"/"+$mode+"/app.log")
    }
    Client ("bash ~/Test-WebLab.sh https://"+$wanIP+" evidence/"+$run+"/https")
    $actual=(Client ("awk '{print `$2}' evidence/"+$run+"/https/status.tsv | paste -sd ' ' -")|Out-String).Trim()
    if($actual -ne '200 200 403 403'){throw ('Unexpected HTTPS statuses: '+$actual)}
    Web ("cd /opt/websec-lab && mkdir -p evidence/"+$run+"/https && sudo docker compose logs --no-color waf > evidence/"+$run+"/https/waf.log && sudo docker compose logs --no-color app > evidence/"+$run+"/https/app.log")
    Client ("mkdir -p evidence/"+$run+"/network; curl -sS --connect-timeout 2 --max-time 3 http://"+$wanIP+":8000/ > evidence/"+$run+"/network/wan8000.txt 2>&1; test `$? -ne 0")
    Web ("cd /opt/websec-lab && mkdir -p evidence/"+$run+"/network; curl -ksS --connect-timeout 2 --max-time 3 https://"+$managementIP+"/ > evidence/"+$run+"/network/dmz-to-lan.txt 2>&1; test `$? -ne 0")
    Firewall "pfctl -sr; pfctl -sn; pfctl -ss" | Set-Content -Encoding utf8 -LiteralPath (Join-Path $local 'pf-rules-nat-states.txt')
    Firewall "grep -E '1900000003|1900000010' /var/log/filter.log | tail -n 50" | Set-Content -Encoding utf8 -LiteralPath (Join-Path $local 'firewall-blocks.log')
    $passed=$true
}finally{
    Web 'bash /opt/websec-lab/Set-LabMode.sh secure'
    Firewall 'test ! -f /tmp/websec-wan-capture.pid || kill -INT $(cat /tmp/websec-wan-capture.pid)'
    Firewall 'test ! -f /tmp/websec-dmz-capture.pid || kill -INT $(cat /tmp/websec-dmz-capture.pid)'
}
& scp.exe @common -r ('labadmin@'+$clientIP+':/home/labadmin/evidence/'+$run) $local
if($LASTEXITCODE -ne 0){throw 'Client evidence transfer failed'}
& scp.exe @common -P 18022 -o HostKeyAlias=websec-web -r ('labadmin@127.0.0.1:/opt/websec-lab/evidence/'+$run) (Join-Path $local 'web-logs')
if($LASTEXITCODE -ne 0){throw 'WAF evidence transfer failed'}
& scp.exe @common ('admin@'+$managementIP+':/tmp/websec-wan.pcap') ('admin@'+$managementIP+':/tmp/websec-dmz.pcap') $local
if($LASTEXITCODE -ne 0){throw 'Packet capture transfer failed'}
@{passed=$passed;wan=$wanIP;client=$clientIP;web='10.10.20.10';modes=$Modes;https=$true;evidence=$local;timestamp=(Get-Date).ToString('o')}|ConvertTo-Json|Set-Content -Encoding utf8 -LiteralPath (Join-Path $local 'result.json')
Write-Output ('PASS: end-to-end evidence saved to '+$local)
