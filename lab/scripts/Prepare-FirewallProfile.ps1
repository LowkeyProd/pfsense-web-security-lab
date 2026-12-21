$ErrorActionPreference='Stop'
$labRoot=Split-Path -Parent $PSScriptRoot
$leaseText=Get-Content -Raw -LiteralPath 'C:\ProgramData\VMware\vmnetdhcp.leases'
$leases=[regex]::Matches($leaseText,'(?s)lease (?<ip>[0-9.]+) \{(?<body>.*?)\}')
$client=@($leases | Where-Object {$_.Groups['body'].Value.Contains('00:50:56:20:10:50')})|Select-Object -Last 1
if(-not $client){throw 'No test-client DHCP lease found'}
$path=Join-Path $labRoot 'configs\pfsense-credentials.json'
if(Test-Path -LiteralPath $path){$profile=Get-Content -Raw -LiteralPath $path|ConvertFrom-Json}else{
    $profile=[PSCustomObject]@{
        admin_user='admin'
        admin_password=([Convert]::ToBase64String([Security.Cryptography.RandomNumberGenerator]::GetBytes(24))).TrimEnd('=').Replace('+','-').Replace('/','_')
        management_url='https://192.168.139.10'
        client_ip=''
    }
}
$profile.client_ip=$client.Groups['ip'].Value
[IO.File]::WriteAllText($path,($profile|ConvertTo-Json),[Text.UTF8Encoding]::new($false))
Write-Output ('Created/updated firewall profile for client '+$profile.client_ip+'. Password saved locally; not printed.')
