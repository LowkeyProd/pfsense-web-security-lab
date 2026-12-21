param(
    [string]$Text,
    [ValidateSet('Enter','Up','Down','Left','Right','Tab','Space','Escape','CtrlL','CtrlC')][string]$Key,
    [switch]$Clear,
    [int]$Tail=5000
)
$ErrorActionPreference='Stop'
$labRoot=Split-Path -Parent $PSScriptRoot
$config=Get-Content -Raw -LiteralPath (Join-Path $labRoot 'configs\serial-credentials.json')|ConvertFrom-Json
$uri='http://127.0.0.1:'+$config.port
$headers=@{Authorization=('Bearer '+$config.token)}
if($Key){
    $Text=switch($Key){
        Enter {"`r"}; Up {"$([char]27)OA"}; Down {"$([char]27)OB"}; Left {"$([char]27)OD"}; Right {"$([char]27)OC"}
        Tab {"`t"}; Space {' '}; Escape {[string][char]27}; CtrlL {[string][char]12}; CtrlC {[string][char]3}
    }
}
if($Text -or $Clear){
    Invoke-RestMethod -Method Post -Uri $uri -Headers $headers -ContentType 'application/json' -Body (@{text=$Text;clear=[bool]$Clear}|ConvertTo-Json -Compress)|Out-Null
    Start-Sleep -Milliseconds 300
}
$result=Invoke-RestMethod -Uri $uri -Headers $headers
Write-Output ('Serial connected: '+$result.connected)
if($result.error){Write-Output $result.error}
$clean=$result.raw -replace '\x1B\[[0-?]*[ -/]*[@-~]','' -replace '\x1B\([A-Z0-9]','' -replace '[\x0E\x0F]',''
Write-Output $clean.Substring([math]::Max(0,$clean.Length-$Tail))
