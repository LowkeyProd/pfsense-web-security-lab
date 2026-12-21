$ErrorActionPreference = 'Stop'
$labRoot = Split-Path -Parent $PSScriptRoot
$env:TEMP = Join-Path $labRoot 'tmp'
$env:TMP = $env:TEMP
$vmwareDir = 'C:\Program Files (x86)\VMware\VMware Workstation'
$utf8 = [Text.UTF8Encoding]::new($false)
function Write-LabFile([string]$Path, [string]$Content) {
    [IO.File]::WriteAllText($Path, $Content.Replace("`r`n", "`n"), $utf8)
}
$key = (Get-Content -Raw -LiteralPath (Join-Path $labRoot 'configs\lab_admin_ed25519.pub')).Trim()
$seedDir = Join-Path $labRoot 'configs\client-seed'
New-Item -ItemType Directory -Force -Path $seedDir | Out-Null
Write-LabFile (Join-Path $seedDir 'meta-data') "instance-id: websec-client-20261221`nlocal-hostname: websec-client`n"
Write-LabFile (Join-Path $seedDir 'network-config') @'
version: 2
ethernets:
  uplink:
    match:
      macaddress: '00:50:56:20:10:50'
    set-name: lab0
    dhcp4: true
'@
Write-LabFile (Join-Path $seedDir 'user-data') @"
#cloud-config
hostname: websec-client
manage_etc_hosts: true
users:
  - name: labadmin
    shell: /bin/bash
    groups: [adm, sudo]
    sudo: ALL=(ALL) NOPASSWD:ALL
    lock_passwd: true
    ssh_authorized_keys:
      - $key
ssh_pwauth: false
disable_root: true
package_update: true
packages:
  - curl
  - openssh-server
  - open-vm-tools
  - jq
growpart:
  mode: auto
  devices: ['/']
resize_rootfs: true
final_message: 'WEBSEC client provisioned'
"@
& (Join-Path $vmwareDir 'mkisofs.exe') -o (Join-Path $labRoot 'iso\client-seed.iso') -V cidata -J -R $seedDir
if ($LASTEXITCODE -ne 0) { throw 'Client seed creation failed' }
$clientDir = Join-Path $labRoot 'vms\websec-client'
New-Item -ItemType Directory -Force -Path $clientDir | Out-Null
$disk = Join-Path $clientDir 'websec-client.vmdk'
if (-not (Test-Path -LiteralPath $disk)) {
    & (Join-Path $vmwareDir 'vmware-vdiskmanager.exe') -r (Join-Path $labRoot 'downloads\ubuntu-24.04-server-cloudimg-amd64.vmdk') -t 0 $disk
    if ($LASTEXITCODE -ne 0) { throw 'Client disk conversion failed' }
    & (Join-Path $vmwareDir 'vmware-vdiskmanager.exe') -x 10GB $disk
    if ($LASTEXITCODE -ne 0) { throw 'Client disk expansion failed' }
}
$vmxPath=Join-Path $clientDir 'websec-client.vmx'
if (-not (Test-Path -LiteralPath $vmxPath)) {
    Write-LabFile $vmxPath @"
.encoding = "UTF-8"
config.version = "8"
virtualHW.version = "21"
displayName = "WebSec - Test Client"
guestOS = "ubuntu-64"
firmware = "efi"
memsize = "1024"
numvcpus = "2"
cpuid.coresPerSocket = "2"
scsi0.present = "TRUE"
scsi0.virtualDev = "lsilogic"
scsi0:0.present = "TRUE"
scsi0:0.fileName = "websec-client.vmdk"
sata0.present = "TRUE"
sata0:0.present = "TRUE"
sata0:0.deviceType = "cdrom-image"
sata0:0.fileName = "$(Join-Path $labRoot 'iso\client-seed.iso')"
sata0:0.startConnected = "TRUE"
ethernet0.present = "TRUE"
ethernet0.connectionType = "nat"
ethernet0.virtualDev = "e1000"
ethernet0.addressType = "static"
ethernet0.address = "00:50:56:20:10:50"
ethernet0.startConnected = "TRUE"
serial0.present = "TRUE"
serial0.fileType = "file"
serial0.fileName = "$(Join-Path $clientDir 'serial-console.log')"
serial0.startConnected = "TRUE"
tools.syncTime = "TRUE"
usb.present = "FALSE"
sound.present = "FALSE"
mks.enable3d = "FALSE"
mainMem.useNamedFile = "TRUE"
workingDir = "$clientDir"
"@
}
Write-Output ('Prepared client VM: ' + $vmxPath)
