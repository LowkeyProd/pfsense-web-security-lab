$ErrorActionPreference = 'Stop'
$labRoot = Split-Path -Parent $PSScriptRoot
$env:TEMP = Join-Path $labRoot 'tmp'
$env:TMP = $env:TEMP
$vmwareDir = 'C:\Program Files (x86)\VMware\VMware Workstation'
$firewallDir = Join-Path $labRoot 'vms\websec-pfsense'
New-Item -ItemType Directory -Force -Path $firewallDir | Out-Null
$diskPath = Join-Path $firewallDir 'websec-pfsense.vmdk'
if (-not (Test-Path -LiteralPath $diskPath)) {
    & (Join-Path $vmwareDir 'vmware-vdiskmanager.exe') -c -s 20GB -a lsilogic -t 0 $diskPath
    if ($LASTEXITCODE -ne 0) { throw 'Firewall disk creation failed' }
}
$vmxPath = Join-Path $firewallDir 'websec-pfsense.vmx'
if (Test-Path -LiteralPath $vmxPath) { throw 'Firewall VM already exists; leaving it unchanged' }
$iso = Get-ChildItem -LiteralPath (Join-Path $labRoot 'iso') -File -Filter '*.iso' | Where-Object { $_.Name -match 'netgate|pfsense' } | Select-Object -First 1
$cdPresent = if ($iso) { 'TRUE' } else { 'FALSE' }
$isoPath = if ($iso) { $iso.FullName } else { Join-Path $labRoot 'iso\netgate-installer-amd64.iso' }
$dmzID = '52 57 45 42 53 45 43 20-12 21 00 00 00 00 00 20'
$vmx = @"
.encoding = "UTF-8"
config.version = "8"
virtualHW.version = "21"
displayName = "WebSec - pfSense Firewall"
guestOS = "freebsd-64"
firmware = "efi"
memsize = "2048"
numvcpus = "2"
cpuid.coresPerSocket = "2"
pciBridge0.present = "TRUE"
scsi0.present = "TRUE"
scsi0.virtualDev = "lsilogic"
scsi0:0.present = "TRUE"
scsi0:0.fileName = "websec-pfsense.vmdk"
sata0.present = "TRUE"
sata0:0.present = "$cdPresent"
sata0:0.deviceType = "cdrom-image"
sata0:0.fileName = "$isoPath"
sata0:0.startConnected = "$cdPresent"
ethernet0.present = "TRUE"
ethernet0.connectionType = "nat"
ethernet0.virtualDev = "e1000"
ethernet0.addressType = "static"
ethernet0.address = "00:50:56:20:00:10"
ethernet0.startConnected = "TRUE"
ethernet1.present = "TRUE"
ethernet1.connectionType = "custom"
ethernet1.vnet = "vmnet1"
ethernet1.virtualDev = "e1000"
ethernet1.addressType = "static"
ethernet1.address = "00:50:56:20:00:30"
ethernet1.startConnected = "TRUE"
ethernet2.present = "TRUE"
ethernet2.connectionType = "pvn"
ethernet2.pvnID = "$dmzID"
ethernet2.virtualDev = "e1000"
ethernet2.addressType = "static"
ethernet2.address = "00:50:56:20:00:20"
ethernet2.startConnected = "TRUE"
serial0.present = "TRUE"
serial0.fileType = "pipe"
serial0.fileName = "\\.\pipe\websec-pfsense-console"
serial0.pipe.endPoint = "server"
serial0.tryNoRxLoss = "FALSE"
serial0.startConnected = "TRUE"
tools.syncTime = "TRUE"
usb.present = "FALSE"
sound.present = "FALSE"
mks.enable3d = "FALSE"
mainMem.useNamedFile = "TRUE"
workingDir = "$firewallDir"
"@
[IO.File]::WriteAllText($vmxPath, $vmx.Replace("`r`n","`n"), [Text.UTF8Encoding]::new($false))
[IO.File]::WriteAllText((Join-Path $labRoot 'configs\network-plan.json'), (@{
    wan=@{network='VMnet8';subnet='192.168.190.0/24';gateway='192.168.190.2';configuration='DHCP'}
    lan=@{network='VMnet1 existing, unchanged';subnet='192.168.139.0/24';firewall='192.168.139.10';host='192.168.139.1';dhcpOnFirewall=$false}
    dmz=@{network='Private VMware LAN segment';pvnID=$dmzID;subnet='10.10.20.0/24';firewall='10.10.20.1';web='10.10.20.10'}
} | ConvertTo-Json -Depth 4), [Text.UTF8Encoding]::new($false))
Write-Output ('Prepared firewall VM: ' + $vmxPath)
Write-Output ('Installer attached: ' + [bool]$iso)
Write-Output 'No host network configuration was changed. Keep pfSense DHCP OFF on the existing management LAN.'
