#!/bin/bash
# Step 4 spike: can an EC2 instance on Floci install Docker and run a container on port 80?
# All output goes to /var/log/user-data.log inside the instance.
exec > /var/log/user-data.log 2>&1
set -x
echo "USERDATA_START $(date -u +%FT%TZ)"
id; uname -a; cat /etc/os-release | head -2
# Capabilities of this container (privileged instances have all of them).
grep Cap /proc/self/status
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y --no-install-recommends docker.io curl ca-certificates iproute2
# No systemd in the default Ubuntu AMI image, so start the Docker daemon by hand in the background.
nohup setsid dockerd > /var/log/dockerd.log 2>&1 &
for i in $(seq 1 30); do docker info >/dev/null 2>&1 && break; sleep 1; done
docker info 2>&1 | head -25
echo "--- dockerd log tail"; tail -20 /var/log/dockerd.log
docker run -d --name web -p 80:80 public.ecr.aws/nginx/nginx:1.27-alpine
sleep 3
docker ps -a
curl -s -o /dev/null -w "local nginx http=%{http_code}\n" http://localhost:80/
echo "USERDATA_DONE $(date -u +%FT%TZ)"
