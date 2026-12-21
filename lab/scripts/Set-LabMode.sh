#!/bin/bash
set -euo pipefail
cd /opt/websec-lab
case "${1:-}" in
  baseline) waf=DetectionOnly; app=0 ;;
  blocking) waf=On; app=0 ;;
  fixed) waf=Off; app=1 ;;
  secure) waf=On; app=1 ;;
  *) echo 'Usage: Set-LabMode.sh baseline|blocking|fixed|secure'; exit 2 ;;
esac
sed -i "s/^WAF_MODE=.*/WAF_MODE=$waf/;s/^APP_SAFE_MODE=.*/APP_SAFE_MODE=$app/" .env
sudo docker compose up -d --force-recreate app waf
printf 'Configured WAF_MODE=%s APP_SAFE_MODE=%s\n' "$waf" "$app"
