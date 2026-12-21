#!/bin/bash
set -euo pipefail
cd /opt/websec-lab
root="evidence/local-smoke-$(date -u +%Y%m%dT%H%M%SZ)"
mkdir -p "$root"
compose() { sudo env WAF_BIND_IP=127.0.0.1 "$@"; }
restore() {
  compose env WAF_MODE=On APP_SAFE_MODE=1 docker compose up -d --force-recreate app waf >/dev/null 2>&1 || true
}
trap restore EXIT
for mode in baseline blocking fixed secure; do
  case "$mode" in
    baseline) waf=DetectionOnly; safe=0; expected='200 200 200 200' ;;
    blocking) waf=On; safe=0; expected='200 200 403 403' ;;
    fixed) waf=Off; safe=1; expected='200 200 200 200' ;;
    secure) waf=On; safe=1; expected='200 200 403 403' ;;
  esac
  compose env WAF_MODE="$waf" APP_SAFE_MODE="$safe" docker compose up -d --force-recreate app waf >/dev/null
  ready=0
  for attempt in $(seq 1 30); do
    if curl -fsS --max-time 2 http://127.0.0.1:8080/ >/dev/null; then ready=1; break; fi
    sleep 1
  done
  test "$ready" = 1
  bash ./Test-WebLab.sh http://127.0.0.1:8080 "$root/$mode"
  actual=$(awk '{print $2}' "$root/$mode/status.tsv" | paste -sd ' ' -)
  if [ "$actual" != "$expected" ]; then echo "Unexpected statuses in $mode: $actual"; exit 1; fi
  if [ "$mode" = baseline ]; then
    grep -q 'Rows: 3' "$root/$mode/sqli.html"
    grep -q '<script>alert("LAB-XSS")</script>' "$root/$mode/xss.html"
  fi
  if [ "$mode" = fixed ]; then
    grep -q 'Rows: 0' "$root/$mode/sqli.html"
    grep -q '&lt;script&gt;' "$root/$mode/xss.html"
  fi
  compose docker compose logs --since=2m --no-color waf > "$root/$mode/waf.log"
  compose docker compose logs --since=2m --no-color app > "$root/$mode/app.log"
done
status=$(curl -ksS --max-time 10 -G https://127.0.0.1:8443/search --data-urlencode "q=missing' OR 1=1 -- " -o "$root/https-sqli.html" -w '%{http_code}')
test "$status" = 403
printf 'HTTPS SQLi status=%s\n' "$status" | tee "$root/https-result.txt"
sudo docker version > "$root/docker-version.txt"
sudo docker compose version > "$root/compose-version.txt"
sudo docker image inspect owasp/modsecurity-crs@sha256:254e73f5add9a16a8a18b170da893bf7604619a0ef1bf4156f9c0a20c42cbcfd > "$root/waf-image.json"
echo "PASS: local app/WAF tests completed; pfSense network path is not included. Evidence: $root"
