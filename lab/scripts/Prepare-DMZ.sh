#!/bin/bash
set -euo pipefail
test "$(hostname)" = websec-web
sudo mkdir -p /opt/websec-lab/config-backups
if [ ! -f /opt/websec-lab/config-backups/50-cloud-init.yaml ]; then
  sudo cp -a /etc/netplan/50-cloud-init.yaml /opt/websec-lab/config-backups/50-cloud-init.yaml
fi
printf '%s\n' 'network: {config: disabled}' | sudo tee /etc/cloud/cloud.cfg.d/99-websec-disable-network-config.cfg >/dev/null
sudo tee /etc/netplan/50-cloud-init.yaml >/dev/null <<'EOF'
network:
  version: 2
  ethernets:
    uplink:
      match:
        macaddress: '00:50:56:20:10:10'
      set-name: lab0
      dhcp4: false
      dhcp6: false
      accept-ra: false
      addresses: [10.10.20.10/24]
      routes:
        - to: default
          via: 10.10.20.1
      nameservers:
        addresses: [10.10.20.1]
EOF
sudo chmod 600 /etc/netplan/50-cloud-init.yaml
sudo netplan generate
cd /opt/websec-lab
sudo docker compose down
sudo tee /etc/systemd/system/websec-lab.service >/dev/null <<'EOF'
[Unit]
Description=WebSec lab WAF and demo application
Requires=docker.service
After=docker.service network-online.target
Wants=network-online.target

[Service]
Type=oneshot
RemainAfterExit=yes
WorkingDirectory=/opt/websec-lab
ExecStart=/usr/bin/docker compose up -d
ExecStop=/usr/bin/docker compose stop
TimeoutStartSec=180

[Install]
WantedBy=multi-user.target
EOF
sudo systemctl daemon-reload
sudo systemctl enable websec-lab.service
echo 'Prepared static DMZ networking for NEXT BOOT. Do not apply it while still connected to NAT. Shut down, switch the VM NIC to the lab private LAN segment, then boot.'
