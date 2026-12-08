#!/bin/bash
# Second attempt inside an UNPRIVILEGED instance: Docker with no iptables, no bridge, vfs storage, host network.
pgrep -a dockerd || (nohup setsid dockerd --iptables=false --ip6tables=false --bridge=none --storage-driver=vfs > /var/log/dockerd-min.log 2>&1 &)
for i in $(seq 1 20); do docker info >/dev/null 2>&1 && break; sleep 1; done
echo "--- pull"; timeout 120 docker pull -q public.ecr.aws/nginx/nginx:1.27-alpine 2>&1 | tail -3
echo "--- run"; timeout 60 docker run -d --name web2 --network host public.ecr.aws/nginx/nginx:1.27-alpine 2>&1 | tail -3
sleep 3
echo "--- ps"; docker ps -a --format '{{.Names}} {{.Status}}'
echo "--- curl"; curl -s -m 5 -o /dev/null -w 'nginx http=%{http_code}\n' http://localhost:80/
echo "--- dockerd log"; grep -iE 'error|denied|fail' /var/log/dockerd-min.log | tail -5
