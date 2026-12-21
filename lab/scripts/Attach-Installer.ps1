param(
    [Parameter(Mandatory=$true)][string]$InstallerPath,
    [string]$ExpectedSHA256
)
$ErrorActionPreference='Stop'
$labRoot=Split-Path -Parent $PSScriptRoot
$env:TEMP=Join-Path $labRoot 'tmp'
$env:TMP=$env:TEMP
$source=Get-Item -LiteralPath $InstallerPath
if(-not $source.PSIsContainer -and $source.Extension -in @('.gz','.iso')){}else{throw 'Select an official AMD64 ISO or ISO.GZ installer file'}
$actual=(Get-FileHash -Algorithm SHA256 -LiteralPath $source.FullName).Hash
if($ExpectedSHA256 -and $actual -ne $ExpectedSHA256){throw 'Installer checksum mismatch'}
$isoPath=Join-Path $labRoot 'iso\netgate-installer-amd64.iso'
if($source.Extension -eq '.gz'){
    if($source.Name -notmatch '\.iso\.gz$'){throw 'This is not an ISO.GZ installer; do not use a memstick image for this VM'}
    $inputStream=[IO.File]::OpenRead($source.FullName)
    try{
        $gzip=[IO.Compression.GZipStream]::new($inputStream,[IO.Compression.CompressionMode]::Decompress)
        try{
            $outputStream=[IO.File]::Create($isoPath)
            try{$gzip.CopyTo($outputStream)}finally{$outputStream.Dispose()}
        }finally{$gzip.Dispose()}
    }finally{$inputStream.Dispose()}
}elseif($source.FullName -ne $isoPath){Copy-Item -LiteralPath $source.FullName -Destination $isoPath}
$vmxPath=Join-Path $labRoot 'vms\websec-pfsense\websec-pfsense.vmx'
$running=@(& 'C:\Program Files (x86)\VMware\VMware Workstation\vmrun.exe' list)
if($running -contains $vmxPath){throw 'Firewall VM must be powered off before attaching the installer'}
$vmx=[IO.File]::ReadAllText($vmxPath)
$vmx=[regex]::Replace($vmx,'(?m)^sata0:0.fileName = .*$',('sata0:0.fileName = "'+$isoPath+'"'))
$vmx=[regex]::Replace($vmx,'(?m)^sata0:0.present = .*$', 'sata0:0.present = "TRUE"')
$vmx=[regex]::Replace($vmx,'(?m)^sata0:0.startConnected = .*$', 'sata0:0.startConnected = "TRUE"')
[IO.File]::WriteAllText($vmxPath,$vmx,[Text.UTF8Encoding]::new($false))
[IO.File]::WriteAllText((Join-Path $labRoot 'evidence\installer-checksum.txt'),"File: $($source.Name)`nSHA256: $actual`nCompared against vendor value: $([bool]$ExpectedSHA256)`n",[Text.UTF8Encoding]::new($false))
Write-Output ('Installer attached: '+$isoPath)
if(-not $ExpectedSHA256){Write-Warning 'Hash recorded only. Compare with the official checksum before booting the installer.'}
