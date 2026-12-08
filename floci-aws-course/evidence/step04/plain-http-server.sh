#!/bin/bash
# Serve HTTP on port 80 with a plain process (no Docker) to test SG port publishing.
command -v python3 >/dev/null || (DEBIAN_FRONTEND=noninteractive apt-get install -y -qq python3-minimal >/dev/null 2>&1)
mkdir -p /srv/www && echo "hello from $(hostname) via plain python on port 80" > /srv/www/index.html
cd /srv/www && (nohup setsid python3 -m http.server 80 --bind 0.0.0.0 > /var/log/http.log 2>&1 &)
sleep 2; curl -s -m 5 http://localhost:80/
