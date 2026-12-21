$ErrorActionPreference = 'Stop'
$labRoot = Split-Path -Parent $PSScriptRoot
$env:TEMP = Join-Path $labRoot 'tmp'
$env:TMP = $env:TEMP
$vmwareDir = 'C:\Program Files (x86)\VMware\VMware Workstation'
$utf8 = [Text.UTF8Encoding]::new($false)
function Write-LabFile([string]$Path, [string]$Content) {
    [IO.File]::WriteAllText($Path, $Content.Replace("`r`n", "`n"), $utf8)
}
$keyPath = Join-Path $labRoot 'configs\lab_admin_ed25519'
if (-not (Test-Path -LiteralPath $keyPath)) {
    & ssh-keygen.exe -t ed25519 -f $keyPath -N '' -C 'websec-lab-admin' -q
    if ($LASTEXITCODE -ne 0) { throw 'SSH key creation failed' }
}
$publicKey = (Get-Content -Raw -LiteralPath ($keyPath + '.pub')).Trim()
$doc = Get-Content -Raw -Encoding utf8 -LiteralPath (Join-Path (Split-Path $labRoot -Parent) 'pfSense_Firewall_XSS_SQLi_Guide.md')
$extractions = @(
    @{Name='app.py'; Pattern='(?s)### 9\.2\..*?```python\r?\n(.*?)```'},
    @{Name='Dockerfile'; Pattern='(?s)### 9\.3\..*?```dockerfile\r?\n(.*?)```'},
    @{Name='compose.yaml'; Pattern='(?s)### 9\.4\..*?```yaml\r?\n(.*?)```'}
)
foreach ($item in $extractions) {
    $match = [regex]::Match($doc, $item.Pattern)
    if (-not $match.Success) { throw ('Missing code block: ' + $item.Name) }
    Write-LabFile (Join-Path $labRoot ('app\' + $item.Name)) $match.Groups[1].Value
}
Write-LabFile (Join-Path $labRoot 'app\.env') @'
WAF_MODE=On
APP_SAFE_MODE=1
WAF_BIND_IP=10.10.20.10
WAF_HTTP_PORT=8080
WAF_HTTPS_PORT=8443
CRS_IMAGE=owasp/modsecurity-crs@sha256:254e73f5add9a16a8a18b170da893bf7604619a0ef1bf4156f9c0a20c42cbcfd
'@
$seedDir = Join-Path $labRoot 'configs\web-seed'
New-Item -ItemType Directory -Force -Path $seedDir | Out-Null
Write-LabFile (Join-Path $seedDir 'meta-data') "instance-id: websec-web-20261221`nlocal-hostname: websec-web`n"
Write-LabFile (Join-Path $seedDir 'network-config') @'
version: 2
ethernets:
  uplink:
    match:
      macaddress: '00:50:56:20:10:10'
    set-name: lab0
    dhcp4: true
'@
$userData = @"
#cloud-config
hostname: websec-web
manage_etc_hosts: true
users:
  - name: labadmin
    shell: /bin/bash
    groups: [adm, sudo]
    sudo: ALL=(ALL) NOPASSWD:ALL
    lock_passwd: true
    ssh_authorized_keys:
      - $publicKey
ssh_pwauth: false
disable_root: true
package_update: true
packages:
  - openssh-server
  - open-vm-tools
  - ca-certificates
  - curl
  - jq
growpart:
  mode: auto
  devices: ['/']
resize_rootfs: true
write_files:
  - path: /opt/websec-bootstrap.sh
    permissions: '0755'
    content: |
      #!/bin/bash
      set -euo pipefail
      export DEBIAN_FRONTEND=noninteractive
      install -m 0755 -d /etc/apt/keyrings
      curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
      chmod a+r /etc/apt/keyrings/docker.asc
      printf '%s\n' 'Types: deb' 'URIs: https://download.docker.com/linux/ubuntu' 'Suites: noble' 'Components: stable' 'Architectures: amd64' 'Signed-By: /etc/apt/keyrings/docker.asc' > /etc/apt/sources.list.d/docker.sources
      apt-get update
      apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
      systemctl enable --now docker
      mkdir -p /opt/websec-lab/evidence
      chown -R labadmin:labadmin /opt/websec-lab
      touch /opt/websec-bootstrap-complete
runcmd:
  - [bash, -c, '/opt/websec-bootstrap.sh > /var/log/websec-bootstrap.log 2>&1']
final_message: 'WEBSEC cloud-init finished after `$UPTIME seconds'
"@
Write-LabFile (Join-Path $seedDir 'user-data') $userData
& (Join-Path $vmwareDir 'mkisofs.exe') -o (Join-Path $labRoot 'iso\web-seed.iso') -V cidata -J -R $seedDir
if ($LASTEXITCODE -ne 0) { throw 'Seed ISO creation failed' }
$sourceDisk = Join-Path $labRoot 'downloads\ubuntu-24.04-server-cloudimg-amd64.vmdk'
$checksumLine = Get-Content -LiteralPath (Join-Path $labRoot 'downloads\SHA256SUMS') | Where-Object { $_ -match '\s\*?ubuntu-24\.04-server-cloudimg-amd64\.vmdk$' }
if (-not $checksumLine) { throw 'Expected vendor checksum missing' }
$expected = ($checksumLine -split '\s+')[0]
$actual = (Get-FileHash -Algorithm SHA256 -LiteralPath $sourceDisk).Hash
if ($actual -ne $expected) { throw 'Ubuntu image checksum mismatch' }
Write-LabFile (Join-Path $labRoot 'evidence\ubuntu-image-checksum.txt') "Source: https://cloud-images.ubuntu.com/releases/noble/release/`nSHA256: $actual`nVerified: $([DateTime]::UtcNow.ToString('o'))`n"
$webDir = Join-Path $labRoot 'vms\websec-web'
New-Item -ItemType Directory -Force -Path $webDir | Out-Null
$webDisk = Join-Path $webDir 'websec-web.vmdk'
if (-not (Test-Path -LiteralPath $webDisk)) {
    & (Join-Path $vmwareDir 'vmware-vdiskmanager.exe') -r $sourceDisk -t 0 $webDisk
    if ($LASTEXITCODE -ne 0) { throw 'Disk conversion failed' }
    & (Join-Path $vmwareDir 'vmware-vdiskmanager.exe') -x 30GB $webDisk
    if ($LASTEXITCODE -ne 0) { throw 'Disk expansion failed' }
}
$vmxPath = Join-Path $webDir 'websec-web.vmx'
if (-not (Test-Path -LiteralPath $vmxPath)) {
    Write-LabFile $vmxPath @"
.encoding = "UTF-8"
config.version = "8"
virtualHW.version = "21"
displayName = "WebSec - Ubuntu Web WAF"
guestOS = "ubuntu-64"
firmware = "efi"
memsize = "2048"
numvcpus = "2"
cpuid.coresPerSocket = "2"
scsi0.present = "TRUE"
scsi0.virtualDev = "lsilogic"
scsi0:0.present = "TRUE"
scsi0:0.fileName = "websec-web.vmdk"
sata0.present = "TRUE"
sata0:0.present = "TRUE"
sata0:0.deviceType = "cdrom-image"
sata0:0.fileName = "$(Join-Path $labRoot 'iso\web-seed.iso')"
sata0:0.startConnected = "TRUE"
ethernet0.present = "TRUE"
ethernet0.connectionType = "nat"
ethernet0.virtualDev = "e1000"
ethernet0.addressType = "static"
ethernet0.address = "00:50:56:20:10:10"
ethernet0.startConnected = "TRUE"
serial0.present = "TRUE"
serial0.fileType = "file"
serial0.fileName = "$(Join-Path $webDir 'serial-console.log')"
serial0.startConnected = "TRUE"
tools.syncTime = "TRUE"
usb.present = "FALSE"
sound.present = "FALSE"
mks.enable3d = "FALSE"
mainMem.useNamedFile = "TRUE"
workingDir = "$webDir"
snapshot.redoNotWithParent = "FALSE"
isolation.tools.copy.disable = "TRUE"
isolation.tools.paste.disable = "TRUE"
"@
}
Write-Output ('Prepared VM: ' + $vmxPath)
Write-Output 'Web VM initially uses NAT only for OS/Docker provisioning. Move it to the isolated DMZ before publishing the demo.'
