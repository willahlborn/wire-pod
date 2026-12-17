#!/usr/bin/env bash
# Idempotent install of vector-search-proxy on the wire-pod LXC. Run from the dir holding these files.
set -euo pipefail
D=/opt/vector-proxy
command -v python3 >/dev/null && python3 -c 'import ensurepip' 2>/dev/null || { apt-get update -qq && apt-get install -y -qq python3-venv; }
install -d -m 755 "$D"
install -m 644 proxy.py allowed_domains.txt "$D"/
[ -x "$D/venv/bin/pip" ] || { rm -rf "$D/venv"; python3 -m venv "$D/venv"; }
"$D/venv/bin/pip" install -q --upgrade 'anthropic>=2,<3' fastapi uvicorn
install -m 644 vector-proxy.service /etc/systemd/system/vector-proxy.service
systemctl daemon-reload
systemctl enable --now vector-proxy
systemctl restart vector-proxy
for i in $(seq 1 15); do curl -fsS http://127.0.0.1:8090/healthz && echo && exit 0; sleep 1; done
echo "vector-proxy did not come up"; journalctl -u vector-proxy -n 30 --no-pager; exit 1
