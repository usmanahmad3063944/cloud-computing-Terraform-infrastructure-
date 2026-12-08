#!/bin/bash
# Retry Docker inside a PRIVILEGED instance with a storage setup that works nested.
# $1 = vfs | tmpfs
MODE=$1
pkill dockerd; sleep 3; pkill containerd; sleep 1
rm -rf /var/lib/docker/*
if [ "$MODE" = tmpfs ]; then
  mount -t tmpfs -o size=1g tmpfs /var/lib/docker && echo "mounted tmpfs on /var/lib/docker"
  ARGS=""
else
  ARGS="--storage-driver=vfs"
fi
(nohup setsid dockerd $ARGS > /var/log/dockerd-$MODE.log 2>&1 &)
for i in $(seq 1 30); do docker info >/dev/null 2>&1 && break; sleep 1; done
docker info 2>/dev/null | grep -E 'Storage Driver'
START=$(date +%s)
docker run -d --name web -p 80:80 public.ecr.aws/nginx/nginx:1.27-alpine 2>&1 | tail -2
echo "pull+start took $(( $(date +%s) - START ))s"
sleep 2
docker ps --format '{{.Names}} {{.Status}} {{.Ports}}'
curl -s -m 5 -o /dev/null -w "inside instance: nginx http=%{http_code}\n" http://localhost:80/
du -sh /var/lib/docker 2>/dev/null
