#!/bin/bash
set -euo pipefail
base="${1:?Usage: Test-WebLab.sh http[s]://PFSENSE-WAN-IP [evidence-dir]}"
out="${2:-evidence-$(date -u +%Y%m%dT%H%M%SZ)}"
mkdir -p "$out"
printf 'UTC=%s\nBASE=%s\n' "$(date -u --iso-8601=seconds)" "$base" > "$out/manifest.txt"
for name in normal missing sqli xss; do
  case "$name" in
    normal) path=search; payload=Keyboard ;;
    missing) path=search; payload=missing ;;
    sqli) path=search; payload="missing' OR 1=1 -- " ;;
    xss) path=xss; payload='<script>alert("LAB-XSS")</script>' ;;
  esac
  printf '%s\n' "$payload" > "$out/$name.request.txt"
  status=$(curl -ksS --connect-timeout 5 --max-time 15 -G "${base%/}/$path" \
    --data-urlencode "q=$payload" -D "$out/$name.headers" -o "$out/$name.html" \
    -w '%{http_code}')
  printf '%s\t%s\n' "$name" "$status" | tee -a "$out/status.tsv"
done
echo "Saved HTTP responses to $out. Correlate with WAF/firewall logs before drawing conclusions."
